# OVIP ACE

UVM verification IP for **AMBA ACE** and **ACE-Lite** (ARM IHI 0022H),
built as an extension of [`ovip_axi`](../ovip_axi/). One agent covers both
profiles via a runtime `cfg.profile` switch.

---

> # :rotating_light: READ THIS FIRST :rotating_light:
>
> ## **THIS VIP WAS WRITTEN ENTIRELY BY AN AI (Claude, by Anthropic).**
> ## **IT HAS *NOT* BEEN FUNCTIONALLY VERIFIED BY A HUMAN.**
>
> **What that means, concretely:**
>
> - The code **compiles cleanly** on Questa and the coherent-loopback example
>   **runs to `UVM_ERROR : 0`** for basic AR/AW/R traffic with the ACE coherency
>   fields (AxDOMAIN / AxSNOOP, RRESP\[3:2\]) and for one injected snoop, which
>   both monitors report (`ACE_MON/SNOOP`). That is the *only* thing that has
>   been observed to work.
> - **Snoop responses with data (CD), RACK / WACK sequencing, the cache-line
>   and ACE-Lite protocol checks, and the scoreboard have NOT been confirmed in
>   simulation.**
> - No regression exists for this VIP. No waveform has been reviewed against the
>   spec. Treat every check and every driven signal as **unproven** until you
>   verify it yourself.
>
> **Do not use this in a sign-off environment as-is.** It is published as a
> starting point for the community to verify and harden. If you want to help,
> see [CONTRIBUTING.md](CONTRIBUTING.md) -- **verifying the VIP is the number-one
> wanted contribution.**

---

Release history is in [CHANGELOG.md](CHANGELOG.md).

---

## At a glance

`ovip_ace` reuses the entire AXI request/response engine and layers the ACE
additions on top through inheritance and a parameterized virtual-interface type:

| Piece | How it extends AXI |
|---|---|
| `ovip_ace_agent_if` | AXI signals (identical names) + ACE additions: AR/AW DOMAIN/SNOOP/BAR, AWUNIQUE, widened RRESP\[3:0\], AC/CR/CD snoop channels, RACK/WACK. |
| `ovip_ace_trans` | `extends ovip_axi_trans`; adds direction, domain, snoop, bar, awunique, IsShared/PassDirty, and the snoop-request fields. `compare()` and `diff()` cover them: the AR/AW/R additions for a master-initiated item, the AC/CR/CD fields alone for a snoop. |
| `ovip_ace_agent_config` | `extends ovip_axi_agent_config`; adds `profile`, `cache_line_size`, snoop-channel widths, capability advertisements. |
| `ovip_ace_master_driver` | `extends ovip_axi_master_driver`; drives the AR/AW additions, samples RRESP\[3:2\], responds to snoops (AC->CR/CD), pulses RACK/WACK. |
| `ovip_ace_slave_driver` | `extends ovip_axi_slave_driver`; drives RRESP\[3:2\], injects snoop requests via `push_snoop()` (ACE profile only; a reset drops the snoops that still wait). |
| `ovip_ace_monitor` | `extends ovip_axi_monitor`; reconstructs full ACE transactions, monitors the snoop channels, runs the D3/D5/D11 protocol checks. |
| `ovip_ace_scoreboard` | `extends ovip_axi_scoreboard`; adds a snoop analysis export. |

## Integrating into your environment

```sh
# 1) Tell the filelist where this repo is.
export OVIP_ROOT=/path/to/ovip

# 2) Add ovip_ace.f to your compile step. It pulls in ovip_axi.f transitively.
#    vlog -sv -mfcu -f $OVIP_ROOT/verif/ovip_ace/ovip_ace.f
```

See [`ovip_ace.f`](ovip_ace.f) for the VCS / Xcelium invocations.

### ACE and plain AXI agents in one test

`ovip_ace_agent::build_phase` sets a UVM factory type override from
`ovip_axi_trans` to `ovip_ace_trans`. The VIP needs it: the `ovip_axi` code
that it inherits creates the items it works on (the copy of each request
that the monitor hands to the slave sequence, the copies of the scoreboard),
and each must be an `ovip_ace_trans` to keep the ACE fields.

The override is global. It is not limited to the ACE agent:

- A plain `ovip_axi` agent in the same test gets `ovip_ace_trans` items too,
  from its monitor and in its slave sequence. Their ACE fields stay at the
  default values and the AXI fields work as usual.
- A type override of `ovip_axi_trans` that the test set before the agent was
  built is replaced.
- Every ACE agent after the first prints the UVM note `[TPREGR]` when it sets
  the override again.

## Profiles

- **`OVIP_ACE_PROFILE_ACE`** -- the full spec: snoop channels, RACK/WACK,
  RRESP\[3:2\], AWUNIQUE, the full AxSNOOP/AxDOMAIN envelope.
- **`OVIP_ACE_PROFILE_ACE_LITE`** -- IO-coherent subset: no snoop channels, no
  RACK/WACK, RRESP\[3:2\] tied off; permitted transactions restricted to the
  Table D11-1 / D11-2 subset (enforced by the monitor).

## Randomizing an `ovip_ace_trans`

The constraints of `ovip_ace_trans` keep a randomized item inside the tables
of IHI 0022H that do not depend on the agent:

| Constraint | What it gives |
|---|---|
| `c_direction_default` | `direction` is `OVIP_ACE_INITIATING` (a soft constraint). Write `direction == OVIP_ACE_SNOOP` in the `with` block for a snoop item. |
| `c_snoop_msb`, `c_snoop_legal` | `snoop` is an ARSNOOP encoding of Table D3-7 for a read, and an AWSNOOP encoding of Table D3-8 for a write. |
| `c_domain_consistent_with_snoop` | `domain` is one that Table D3-7 or D3-8 allows for that transaction type. |
| `c_awunique_default` | Table D3-9: `awunique` is 1 for WriteEvict and 0 for WriteClean. For every other item it is 0 (a soft constraint): write `awunique == 1` to assert it. |
| `c_no_barriers` | `bar` is `OVIP_ACE_BAR_NORMAL_RESPECT`. |

The last four rows are on the AR/AW fields and hold whatever the direction
is: a `with` block that asks for a combination outside the tables makes
`randomize()` fail. A snoop item does not use these fields.

The item does not know the agent's config, so the caller constrains the rest:
the cache line rules of Table D3-10 (address, `len`, `size`, `burst`), the
ACE-Lite subset of Tables D11-1 and D11-2, and the fields of `ovip_axi_trans`
(see the [`ovip_axi` README](../ovip_axi/README.md)). No driver checks an item
before it goes on the wire. The monitor reports what it sees there.

## Compile-Time Defines

| Define | Default | Meaning |
|---|---|---|
| `OVIP_ACE_MAX_ACADDR_WIDTH` | `OVIP_AXI_MAX_ADDR_WIDTH` | Snoop address bus wire width. |
| `OVIP_ACE_MAX_CDDATA_WIDTH` | `OVIP_AXI_MAX_DATA_WIDTH` | Snoop data bus wire width. |
| `OVIP_INPUT_SKEW` | `1step` | Input skew of the interface's clocking blocks (`monitor_cb`, `master_cb`, `slave_cb`): the value from before the clock edge. Shared by every OVIP VIP (`ovip_common/ovip_common_defines.sv`). |
| `OVIP_OUTPUT_SKEW` | `0` | Output skew of the same clocking blocks. |

The AXI-side width defines (`OVIP_AXI_MAX_DATA_WIDTH`, etc.) apply as usual.

## Example

[`examples/ovip_ace/01_coherent_loopback/`](../../examples/ovip_ace/01_coherent_loopback/)
brings up a master + interconnect/slave ACE agent, runs coherent writes and
reads, and injects one snoop. It checks that each read returns the written
data and that the master's monitor reports the snoop. `make` to run it. (See
the banner above for what is and is not verified.)

## Spec coverage (as written, unverified)

The monitor contains inline checks derived from IHI 0022H: reserved
AxSNOOP/ACSNOOP encodings, domain/snoop consistency (D3.1.1), cache-line-size
addressing (D3.1.6), AWUNIQUE/WriteEvict rules (D3-9 / D2.1.2), the ACE-Lite
permitted subset (D11), snoop-response consistency (D3.7 / D5.4), and RACK/WACK
sequencing (D6.2). **None of these checks has been validated against a known-good
or known-bad stimulus.**

## License

Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
