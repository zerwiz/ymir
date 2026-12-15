#!/usr/bin/env python3
"""house_quiet.py — the faults that stop the house without a word (plan 430).

  house_quiet.py [--home DIR]     one line per finding: key <TAB> message. Read-only, except the disk's once-a-day mark.

  disk_low:/       under BOX_DISK_PAGE_GIB (25) free, naming the largest reclaimable caches and build output
  home-deleted     tracked files gone from the home's working tree
  corrupt:<what>   NUL bytes in a queue or state file, zero-byte objects in the home's git store
  usage-limit:<h>  every agent pane of one harness is stopped at its usage limit
  review-seat:<id> a review seat still "working" after hours of silence
  signin-door:<f>  a file the sign-in bridge must read is unreadable
  secret:<f>       a gate file is world-readable
The last two read the paths named under `watch:` in <home>/config/alarm-tiers.yaml
(must_read, private_files). Env: YMIR_HOME · BOX_DISK_PAGE_GIB · QUIET_DISK_FREE_GIB (test) · QUIET_HERDR.
Exit: 0 · 2 usage.
"""
# card:
#   id: house-quiet
#   does: find the faults that stop the house silently (low disk, deleted home files, corrupt state, usage limits, wedged review seats)
#   when: everything stalled and nothing said so; corrupt state; deleted files in the home; every worker blocked
#   run: bin/ward/house_quiet.py
#   effect: read, write
#   test: bin/notify/tests/test_alarm_tiers.sh
#   reason: house_probe judges disk and containers for Garmr; nothing read the home, the state files or the panes
# end card
from __future__ import annotations

import collections
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

GIB = 1024 ** 3
RECLAIMABLE = ("~/.cache", "~/work", "~/CodeP", "~/ymir/.yggdrasil", "~/.local/share/Trash", "~/.npm",
               "~/.cargo/registry", "~/Downloads")
# only the harness's own stop notice, never an agent writing about limits
LIMIT = re.compile(r"you(’|')?ve (hit|reached) your [a-z0-9 -]{0,30}limit|/rate-limit-options|"
                   r"stop and wait for (the )?limit to reset", re.I)


def run(argv: list[str], timeout: int = 60) -> str:
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def disk(state: Path) -> list[tuple[str, str]]:
    line = float(os.environ.get("BOX_DISK_PAGE_GIB") or 25)
    free = float(os.environ.get("QUIET_DISK_FREE_GIB") or shutil.disk_usage("/").free / GIB)
    if free >= line:
        return []
    mark = state / "alarms" / f"disk-page-{time.strftime('%Y-%m-%d')}"
    if mark.exists():  # once a day per disk, and the sizes are not walked again
        return []
    sizes = []
    for raw in RECLAIMABLE:
        path = os.path.expanduser(raw)
        if os.path.isdir(path):
            out = run(["du", "-sxk", path], 120).split()
            if out and out[0].isdigit():
                sizes.append((int(out[0]) / 1024 / 1024, raw))
    largest = ", ".join(f"{p} {g:.0f} GB" for g, p in sorted(sizes, reverse=True)[:4] if g >= 1) or "none over 1 GB"
    mark.parent.mkdir(parents=True, exist_ok=True)
    mark.touch()
    return [("disk_low:/", f"disk / has {free:.0f} GiB free (line {line:g}) — largest reclaimable: {largest}")]


def home_deleted(home: Path) -> list[tuple[str, str]]:
    if not (home / ".git").exists():
        return []
    gone = [x for x in run(["git", "-C", str(home), "ls-files", "--deleted"]).splitlines() if x]
    return [("home-deleted", f"{len(gone)} tracked file(s) deleted from the home's working tree, first: {gone[0]}")] \
        if gone else []


def corrupt(home: Path, state: Path) -> list[tuple[str, str]]:
    out = []
    for path in [state / ".wake-queue", state / "wake-ledger.log", *sorted(state.glob("*.json"))]:
        try:
            with open(path, "rb") as handle:
                handle.seek(max(0, path.stat().st_size - 1_000_000))
                if b"\0" in handle.read():
                    out.append((f"corrupt:{path.name}", f"NUL bytes in {path}: the file was cut by a crash"))
        except OSError:
            continue
    empty = 0
    for here, _dirs, files in os.walk(home / ".git" / "objects"):
        for name in files:
            try:
                empty += os.path.getsize(os.path.join(here, name)) == 0 and not name.startswith("tmp_")
            except OSError:
                continue
    if empty:
        out.append(("corrupt:home-git", f"{empty} zero-byte object(s) in the home's git store (git fsck)"))
    return out


def usage_limit() -> list[tuple[str, str]]:
    herdr = os.environ.get("QUIET_HERDR") or shutil.which("herdr")
    if not herdr:
        return []
    try:
        agents = (json.loads(run([herdr, "agent", "list"], 20)).get("result") or {}).get("agents") or []
    except ValueError:
        return []
    seats, blocked = collections.Counter(), collections.Counter()
    for agent in agents[:40]:
        harness, pane = agent.get("agent"), agent.get("pane_id")
        if not harness or not pane:
            continue
        seats[harness] += 1
        tail = run([herdr, "agent", "read", pane, "--source", "recent", "--lines", "8", "--format", "text"], 20)
        blocked[harness] += bool(LIMIT.search(tail))
    return [(f"usage-limit:{h}", f"every {h} agent is stopped at its usage limit ({n} of {n} panes wait for a reset)")
            for h, n in seats.items() if n >= 2 and blocked[h] == n]


def review_seats(state: Path) -> list[tuple[str, str]]:
    out = []
    for path in state.glob("*review*.status"):
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").strip().splitlines()
            age = (time.time() - path.stat().st_mtime) / 3600
        except OSError:
            continue
        if lines and re.match(r"working\b", lines[-1]) and 2 <= age <= 24:
            out.append((f"review-seat:{path.stem}", f"review seat {path.stem} is wedged: working and silent for {age:.0f} h"))
    return out


def gate_files(home: Path) -> list[tuple[str, str]]:
    try:
        import yaml

        watch = (yaml.safe_load((home / "config" / "alarm-tiers.yaml").read_text()) or {}).get("watch") or {}
    except Exception:
        return []
    out = []
    for raw in watch.get("must_read") or []:
        path = os.path.expanduser(raw)
        if os.path.exists(path) and not os.access(path, os.R_OK):
            out.append((f"signin-door:{os.path.basename(path)}",
                        f"the sign-in door cannot read {path}: every sign-in would land as a guest"))
    for raw in watch.get("private_files") or []:
        path = os.path.expanduser(raw)
        if os.path.exists(path) and os.stat(path).st_mode & 0o004:
            out.append((f"secret:{os.path.basename(path)}", f"{path} is world-readable"))
    return out


def _resolved_home() -> str:
    """The home through the house resolver (bin/vault/hoard-lib.sh), never a guessed path."""
    root = Path(__file__).resolve().parents[2]
    out = os.environ.get("YMIR_HOME", "").strip()
    if not out:
        out = subprocess.run(["bash", "-c", '. "$1/bin/vault/hoard-lib.sh" && ymir_home_root H && printf %s "$H"',
                              "-", str(root)], capture_output=True, text=True, timeout=15).stdout.strip()
    if not out:
        raise SystemExit("house-quiet: no home resolved (set $YMIR_HOME)")
    return os.path.expanduser(out)


def main(argv: list[str]) -> int:
    if argv[:1] in (["-h"], ["--help"]):
        print(__doc__.split("\n")[0])
        return 0
    if argv and (argv[0] != "--home" or len(argv) != 2):
        print("usage: house_quiet.py [--home DIR]", file=sys.stderr)
        return 2
    home = Path(argv[1] if argv else _resolved_home())
    state = Path(os.environ.get("YMIR_STATE_DIR") or home / "state")
    for probe in (lambda: disk(state), lambda: home_deleted(home), lambda: corrupt(home, state), usage_limit,
                  lambda: review_seats(state), lambda: gate_files(home)):
        try:
            for key, message in probe():
                print(f"{key}\t{message}")
        except Exception as err:  # noqa: BLE001 — one probe's fault never silences the others
            print(f"house-quiet: a probe faulted: {err.__class__.__name__}: {err}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
