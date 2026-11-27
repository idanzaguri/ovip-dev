#!/usr/bin/env python3
"""Static pre-release checks for ovip-dev: what changed since the last public
sync, and whether the per-VIP changelogs and versions are ready for it.

Checks:
  - the working tree is clean and on main
  - the range since the public repo's last "Sync from ovip-dev @ <sha>" commit
  - per VIP: files changed under verif/<vip>/ in that range, the Unreleased
    block of its CHANGELOG, the current version heading, a suggested bump (or
    the cut already made in the range: the heading differs from the synced one)
    (an "Added" subhead means minor, otherwise patch)
  - per VIP: the VERSION file names the version of the changelog's top heading
  - config switches: members added to verif/<vip>/src/<vip>_agent_config.sv in
    the range that the CHANGELOG never names (the v0.4.0 near-miss)
  - check reports: every uvm_warning / uvm_error ID on an agent component or
    sequence (including macros and seqlib/) matches the VIP's README "Check
    Reports" tables in both directions
  - new source files in the range that no package include or filelist pulls in
    (the break an adopter of the public repo hits first)
  - every submodule (bin/runners) points at a commit that exists on its
    remote, so a clone of the pushed ovip-dev can check it out

Usage:
    python3 .claude/skills/release/scripts/release_check.py [--since <sha>]

Exit code 1 when a check fails. Read-only: nothing is modified.
"""
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[4]
VERIF = REPO / "verif"
PUBLIC = "idanzaguri/ovip"
VIPS = ["ovip_common", "ovip_axi", "ovip_apb", "ovip_axi_stream", "ovip_ace"]

MEMBER_RE = re.compile(
    r"^\+(?:\t| {1,4})(?!\s)(?:rand\s+)?"
    r"(?:(?:bit|logic|int|longint|shortint|byte)(?:\s+unsigned|\s+signed)?(?:\s*\[[^\]]+\])?"
    r"|string|real|time|ovip_\w+)"
    r"\s+(\w+)\s*(?:=[^;]*)?;"
)


def git(*args):
    return subprocess.run(["git", "-C", str(REPO), *args], capture_output=True, text=True, check=False).stdout


def last_sync_sha():
    try:
        out = subprocess.run(
            ["gh", "api", f"repos/{PUBLIC}/commits?per_page=100", "--jq", ".[].commit.message"],
            capture_output=True, text=True, check=True,
        ).stdout
    except (subprocess.CalledProcessError, FileNotFoundError):
        return None
    m = re.search(r"Sync from ovip-dev @ ([0-9a-f]{4,})", out)
    return m.group(1) if m else None


def strip_sv_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def parse_check_macros():
    """Return ({macro_name: fixed_id}, {macro_name: param_idx}) for macros in
    verif/ovip_*/src/*_macros.sv that emit uvm_warning or uvm_error."""
    fixed, param = {}, {}
    uvm_re = re.compile(
        r'`uvm_(?:warning|error)\s*\(\s*(?:\{\s*MESSAGE_TAG\s*,\s*"([^"]+)"\s*\}|"([^"]+)"|(\w+))'
    )
    for mf in sorted(VERIF.glob("ovip_*/src/*_macros.sv")):
        joined = strip_sv_comments(mf.read_text()).replace("\\\n", " ")
        for line in joined.splitlines():
            m = re.match(r"^\s*`define\s+(\w+)\s*\(([^)]*)\)\s*(.*)$", line)
            if not m:
                continue
            name, raw_params, body = m.group(1), m.group(2), m.group(3)
            params = [p.strip() for p in raw_params.split(",") if p.strip()]
            um = uvm_re.search(body)
            if not um:
                continue
            lit = um.group(1) or um.group(2)
            if lit:
                fixed[name] = lit
            elif um.group(3) in params:
                param[name] = params.index(um.group(3))
    return fixed, param


def code_check_ids(vdir, macro_fixed, macro_param):
    """uvm_warning / uvm_error IDs reported by agent components and sequences
    under vdir/src (including seqlib/). Skips uvm_info, uvm_fatal, and standalone
    objects/scoreboards (*_agent_config.sv, *_scoreboard.sv, *_trans.sv)."""
    src_dir = vdir / "src"
    if not src_dir.is_dir():
        return set()
    ids = set()
    direct_re = re.compile(
        r'`uvm_(?:warning|error)\s*\(\s*(?:\{\s*MESSAGE_TAG\s*,\s*"([^"]+)"\s*\}|"([^"]+)")'
    )
    for sv in sorted(src_dir.rglob("*.sv")):
        if sv.name.endswith(("_agent_config.sv", "_scoreboard.sv", "_trans.sv", "_macros.sv")):
            continue
        txt = strip_sv_comments(sv.read_text())
        for m in direct_re.finditer(txt):
            ids.add(m.group(1) or m.group(2))
        for mname, cid in macro_fixed.items():
            if re.search(rf"`{mname}\s*\(", txt):
                ids.add(cid)
        for mname, idx in macro_param.items():
            if idx == 0:
                pat = rf'`{mname}\s*\(\s*(?:\{{\s*MESSAGE_TAG\s*,\s*"([^"]+)"\s*\}}|"([^"]+)")'
                for m in re.finditer(pat, txt):
                    ids.add(m.group(1) or m.group(2))
    return ids


def readme_check_ids(vdir):
    """Message IDs listed in the tables under '## Check Reports' in README.md."""
    readme = vdir / "README.md"
    if not readme.is_file():
        return None
    m = re.search(r"^## Check Reports\b(.*?)(?=^## |\Z)", readme.read_text(), re.S | re.M)
    if not m:
        return None
    sub = re.search(r"^### .*", m.group(1), re.S | re.M)
    if not sub:
        return set()
    return set(re.findall(r"^\|\s*`([^`]+)`\s*\|", sub.group(0), re.M))


def unreleased_block(changelog):
    text = changelog.read_text()
    m = re.search(r"^## \[Unreleased\]\s*\n(.*?)(?=^## \[|\Z)", text, re.S | re.M)
    return (m.group(1).strip() if m else ""), text


def current_version(text):
    m = re.search(r"^## \[(\d+\.\d+\.\d+)\]", text, re.M)
    return m.group(1) if m else "none"


def bump(version, kind):
    major, minor, patch = (int(x) for x in version.split("."))
    return f"{major}.{minor + 1}.0" if kind == "minor" else f"{major}.{minor}.{patch + 1}"


def main():
    since = None
    if "--since" in sys.argv:
        since = sys.argv[sys.argv.index("--since") + 1]
    problems = []

    status = git("status", "--porcelain").strip()
    branch = git("rev-parse", "--abbrev-ref", "HEAD").strip()
    head = git("rev-parse", "--short", "HEAD").strip()
    print(f"HEAD {head} on {branch}; working tree {'clean' if not status else 'DIRTY'}")
    if status:
        problems.append("working tree is not clean")
    if branch != "main":
        problems.append(f"on branch {branch}, not main")

    since = since or last_sync_sha()
    if not since:
        problems.append("could not read the last sync sha from the public repo (gh api); pass --since <sha>")
        print("\n".join(f"FAIL: {p}" for p in problems))
        return 1
    rng = f"{since}..HEAD"
    commits = git("log", "--oneline", rng).strip().splitlines()
    print(f"\nlast public sync: {since}; {len(commits)} commit(s) since:")
    for c in commits:
        print(f"  {c}")
    if not commits:
        print("nothing to release")

    macro_fixed, macro_param = parse_check_macros()
    readme_ids_by_vip = {vip: readme_check_ids(VERIF / vip) for vip in VIPS}

    print("\nper VIP:")
    for vip in VIPS:
        vdir = VERIF / vip
        changed = git("diff", "--name-only", rng, "--", str(vdir)).strip().splitlines()
        src_changed = [f for f in changed if not f.endswith(("CHANGELOG.md", "README.md", "CONTRIBUTING.md"))]
        block, text = unreleased_block(vdir / "CHANGELOG.md")
        version = current_version(text)
        was = current_version(git("show", f"{since}:verif/{vip}/CHANGELOG.md"))
        cut = version != was
        subheads = re.findall(r"^### (.+)$", block, re.M)
        kind = "minor" if any(s.startswith("Added") for s in subheads) else ("patch" if block else None)
        if cut:
            suggest = f"cut from {was} in this range"
        else:
            suggest = f"-> {bump(version, kind)} ({kind})" if kind else "unchanged"
        print(f"  {vip:<16} {len(changed):>2} file(s) changed, {len(src_changed):>2} of them source;"
              f" Unreleased: {', '.join(subheads) or 'EMPTY'}; version {version} {suggest}")
        if src_changed and not block and not cut:
            problems.append(f"{vip}: source changed in {rng} but CHANGELOG Unreleased is empty: {', '.join(src_changed)}")
        if cut and block:
            problems.append(f"{vip}: cut to {version} in this range but Unreleased still has entries: {', '.join(subheads)}")
        vfile = vdir / "VERSION"
        if vfile.is_file() and vfile.read_text().strip() != version:
            problems.append(f"{vip}: VERSION says {vfile.read_text().strip()} but CHANGELOG.md is at {version}")

        cfg = vdir / "src" / f"{vip}_agent_config.sv"
        if cfg.is_file():
            cl_added = "\n".join(
                l[1:] for l in git("diff", since, "--", str(vdir / "CHANGELOG.md")).splitlines()
                if l.startswith("+") and not l.startswith("+++")
            )
            diff = git("diff", rng, "--", str(cfg))
            for line in diff.splitlines():
                m = MEMBER_RE.match(line)
                if m and m.group(1) not in cl_added:
                    problems.append(f"{vip}: new config member `{m.group(1)}` is not named in CHANGELOG.md changes since {since}")

        added = [
            f for f in git("diff", "--name-only", "--diff-filter=A", rng, "--", str(vdir)).strip().splitlines()
            if f.endswith(".sv")
        ]
        for f in added:
            name = Path(f).name
            pulled = subprocess.run(["grep", "-rl", name, str(vdir)], capture_output=True, text=True).stdout.split()
            if not [p for p in pulled if p != str(REPO / f) and p.endswith((".sv", ".f"))]:
                problems.append(f"{vip}: new file {f} is not included by any package or filelist")

        r_ids = readme_ids_by_vip[vip]
        if r_ids is not None:
            c_ids = code_check_ids(vdir, macro_fixed, macro_param)
            inherited = (readme_ids_by_vip.get("ovip_axi") or set()) if vip == "ovip_ace" else set()
            missing_doc = sorted((c_ids - inherited) - r_ids)
            stale_doc = sorted(r_ids - c_ids)
            if missing_doc:
                problems.append(f"{vip}: check ID(s) in code missing from README Check Reports: {', '.join(missing_doc)}")
            if stale_doc:
                problems.append(f"{vip}: README Check Reports lists ID(s) not in code: {', '.join(stale_doc)}")

    for line in git("submodule", "status").splitlines():
        sha, path = line.split()[:2]
        sha = sha.lstrip("+-U")
        sub = REPO / path
        subprocess.run(["git", "-C", str(sub), "fetch", "-q", "origin"], capture_output=True, check=False)
        on_remote = subprocess.run(["git", "-C", str(sub), "branch", "-r", "--contains", sha],
                                   capture_output=True, text=True, check=False).stdout.strip()
        branches = [b.strip() for b in on_remote.splitlines() if '->' not in b]
        print(f"\nsubmodule {path} at {sha[:9]}: {'on ' + branches[0] if branches else 'NOT on its remote'}")
        if not on_remote:
            problems.append(f"submodule {path} points at {sha[:9]}, which is not on its remote; push it first")

    try:
        tags = subprocess.run(["gh", "api", f"repos/{PUBLIC}/tags", "--jq", ".[0].name"],
                              capture_output=True, text=True, check=True).stdout.strip()
        print(f"\npublic repo: latest tag {tags}")
    except (subprocess.CalledProcessError, FileNotFoundError):
        print("\npublic repo: could not list tags")

    print()
    if problems:
        print("\n".join(f"FAIL: {p}" for p in problems))
        return 1
    print("release_check: no problems found (compile_check and the regressions are separate steps)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
