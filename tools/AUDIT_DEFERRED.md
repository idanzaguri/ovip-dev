# Audit of 2026-11-11: the low items that are still open

The audit fixes are on the branch `audit-fixes`. Every high and medium item is
fixed there. The items below are small (comments, documentation, a few lines
of code). They were left for a cheaper model. Delete this file in the commit
that closes the last item.

## Rules

- Work on `audit-fixes`. One small commit per item. No push.
- Commit message: look at `git log -8` and match the style. No attribution
  trailer of any kind.
- Never write an em dash or an en dash. Do not use ` -- ` as a dash in new text.
- A user-visible change gets a bullet in `verif/<vip>/CHANGELOG.md` under
  `## [Unreleased]`, under the subhead that fits (the subheads are there).
- After a code change: `python3 tools/compile_check.py`, then the Questa
  regression of that VIP:
  `python3 bin/runners/regr_runner.py --tests verif/<testbench>/lib/regr.yaml --name <name> --max_parallel 8`.
  Pass is `Failed: 0` in `sim/regression/<name>/summary.txt`.
- In a SystemVerilog comment, no line may start with the word Verilator
  (Verilator reads it as a metacomment and the build fails).

## ovip_axi_stream (`verif/ovip_axi_stream`)

1. Parity text. `README.md` ("AXI5 parity" row of the "At a glance" table),
   `CONTRIBUTING.md` (the "AXI5 parity" wanted feature) and the header of
   `src/ovip_axi_stream_monitor.sv` ("per-byte odd parity ... when parity_en is
   set") say that the parity property is declared and the `*chk` signals are
   wired through. Neither exists: the interface has no check signals, nothing
   generates or checks parity, and `cfg.parity_en` is read only by
   `check_config`. Say that. CONTRIBUTING must name all ten check signals of
   spec Table 5-1 (TVALIDCHK, TREADYCHK, TDATACHK, TSTRBCHK, TKEEPCHK,
   TLASTCHK, TIDCHK, TDESTCHK, TUSERCHK, TWAKEUPCHK).
2. `tr.tready_pattern`. Nothing reads this field of `ovip_axi_stream_trans`.
   Remove the field and its line in `do_copy`. In `README.md` remove the "Via
   the transaction" route from the "TREADY patterns" section (two routes
   remain) and "per transaction" from the "TREADY back-pressure" row. Add a
   `Removed` bullet to the CHANGELOG.
3. `README.md`, new short section "Reset": at a reset the master driver
   completes the item it holds and drops it, the receiver goes back to
   `cfg.default_tready_pattern`, the monitor drops every open packet. A test
   must not call `stop_sequences()` on the transmitter's sequencer between the
   reset edge and the next clock edge of the driver. Also say: call
   `put_tready_pattern` from a thread that is synchronized to the interface
   clocking block; from a thread on the raw clock edge the first element of the
   pattern is one cycle short.
4. `src/ovip_axi_stream_agent_config.sv`: `drive_reset_values_when_idle`,
   `num_outstanding_transactions` and `tr_timeout_us` have no reader. Keep the
   fields. Make each comment say that the field has no effect in this version.
5. `NOTICE` line 1 names ovip_axi. It must name ovip_axi_stream, in the same
   form.
6. Comments: `tvalid_assert_time` in the monitor is the time of the first
   handshake, not of the TVALID rise. The comments in
   `src/ovip_axi_stream_trans.sv` say the drivers set `bus_width`: only the
   monitor does. The comment above `exit_from_reset_check` names the edges T1
   and T2 one too early against spec Figure 2-4. In
   `src/seqlib/ovip_axi_stream_simple_packet_seq.sv` the comment says the last
   `ids` element is reused: the code uses 0.
7. `src/ovip_axi_stream_agent.sv`: the agent reads `vif` only in
   `connect_phase`, and the monitor and the drivers read it from
   `uvm_config_db` themselves in `build_phase`, so a `vif` that is set for the
   agent path only ends in `UVM_FATAL MISSING_VIF`. Get `vif` in the agent's
   `build_phase` and set it for the children with `uvm_config_db`, the same
   way the agent passes `cfg`.
8. `xz_handshake_check` in the monitor has no reset guard: X or Z on TVALID on
   the edge where ARESETn is first sampled LOW is reported or not, by thread
   order. Give it the guard that `stability_check` has.

## ovip_axi (`verif/ovip_axi`)

1. `src/ovip_axi_agent_config.sv`: add a `do_copy` that copies every member
   (today `copy()` and `clone()` copy nothing). Include
   `check_undefined_data_lanes` and `allow_wdata_out_of_aw_order`.
2. `check_config` in the same file: report an unset `bus_width` or
   `addr_width`, and a depth below 1 (`wr_out_of_order_depth`,
   `wr_resp_out_of_order_depth`, `rd_out_of_order_depth`,
   `wr_interleave_depth`, `rd_interleave_depth`).
3. `src/ovip_axi_master_driver.sv`: when the driver accepts a read item, clear
   its `data_beats` (an item that is sent again keeps its old beats today).
4. `src/seqlib/ovip_axi_simple_rd_bursts_seq.sv` and
   `ovip_axi_simple_wr_bursts_seq.sv`: when the caller gives no `addr`, the
   random address must keep the burst inside 4KB, and a WRAP burst aligned to
   its beat size.
5. `drive_reset_values` in `src/ovip_axi_master_driver.sv` and in
   `src/ovip_axi_slave_driver.sv` drives all five channels whatever
   `cfg.interface_type` is. Drive only the channels of the interface type. The
   slave drives `bvalid` twice: once is enough.
6. Docs: `CONTRIBUTING.md` lists WRAP burst support as a wanted feature. It is
   implemented: remove the item. `tools/WRAP_IMPLEMENTATION.md`: add a status
   line on top (implemented, kept as design notes) and fix its row in
   `tools/README.md`. `README.md`: the path `src/seq/` is `src/seqlib/`; the
   sentence "Every source file opens with a short header" is not true, change
   the sentence.
7. `README.md`: say what `OVIP_AXI_DISABLE_XZ_AND_SIGNALS_STABILITY_CHECKS`
   leaves on (the X/Z check on VALID and READY). The header of
   `src/seqlib/ovip_axi_base_slave_sequence.sv` names a `uvm_fatal` for FIXED
   and WRAP that does not exist: remove the sentence.
8. `examples/ovip_axi/03_axi3_write_interleaving/README.md` and
   `interleave_example.sv` say the slave monitor enforces
   `wr_out_of_order_depth`. It no longer does: the monitor checks that first W
   beats follow the AW order and that the interleaving stays inside
   `wr_interleave_depth`. Fix the text.
9. `README.md` says the master drives zero on bytes under a strobe hole. The
   driver drives the data of the sequence there. Fix the sentence.

## ovip_apb (`verif/ovip_apb`)

1. `log_line()` in `src/ovip_apb_trans.sv` prints "  OKAY" with two leading
   spaces. Remove them.
2. `request_stable` in `src/ovip_apb_monitor.sv`: the stability checks of
   PADDR and PSTRB still report a lane that holds X in both cycles as a
   change. Treat them as PWDATA is treated now.

## ovip_ace (`verif/ovip_ace`)

1. `CONTRIBUTING.md`, known gaps: add the monitor checks that do not exist
   (reset values on AC, CR and CD, AxCACHE against AxDOMAIN, the cache line
   rules on writes, RRESP[3:2] per Table D3-15, the CRRESP rules of Table
   D3-22, ACADDR alignment, the D6.2 ordering).

## Known and not planned in this batch

- A reset that kills a master driver inside `get_next_item`, in the time step
  in which a sequence calls `start_item`, can give "Get_next_item called
  twice" (ovip_apb and ovip_axi_stream, found by reading).
- The new features: AXI5-Stream parity, stream interleaving in the transmitter,
  AXI exclusive access, AXI3 locked access, WUSER and RUSER per beat, the
  low-power interface, ACE Evict and the single R transfer types, the ACE cache
  model.
