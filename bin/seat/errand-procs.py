#!/usr/bin/env python3
"""errand-procs.py — the processes an errand's worker left running in its worktree, listed or stopped.

WHY (2026-12-03). A worker starts test daemons, dev servers, replays, browsers and MCP servers, and when its
seat closed nothing stopped them: on a dev box they kept burning CPU for days after their terminals were gone.
seat-reap.sh calls this when it closes a seat, so a finished errand leaves nothing running behind it.

WHAT IS THE WORKER'S (all three must hold, so nothing of the operator's is touched):
  · same user, and its working directory is the worktree or under it
  · it started AFTER the worktree was born (the worktree's `.git` entry): older than the errand, not the errand's
  · it is not an editor, a terminal or a file manager (a window the operator may hold open there)
The caller and its ancestors are never in the list.

    errand-procs.py list <worktree>              who would be stopped, and why (nothing is sent)
    errand-procs.py stop <worktree> [--grace N]  TERM each, wait N s (default 5), KILL what is left

Containers are not processes of the worktree: a worker's container carries its label (the container law).
Test seam: ERRAND_PROCS_ROOT (a fake /proc is NOT supported for stop; the test uses its own real sleeps).
Exit: 0 done (or nothing to stop) · 2 usage.
"""
# card:
#   id: errand-procs
#   does: list or stop what an errand's worker left running in its worktree when the seat closes
#   when: a closed errand left daemons running; list or stop what its worker started in the worktree
#   run: bin/seat/errand-procs.py list <worktree>
#   effect: read, write
#   test: bin/seat/tests/test_errand_procs.sh
#   reason: seat-reap closes the pane and the workspace; nothing stopped the daemons a worker had started
# end card
from __future__ import annotations

import os
import signal
import sys
import time

NEVER = {"zed", "zed-editor", "code", "codium", "cursor", "nvim", "vim", "emacs", "helix", "hx", "kate",
         "alacritty", "kitty", "foot", "ghostty", "wezterm", "wezterm-gui", "gnome-terminal", "konsole",
         "nautilus", "thunar", "dolphin", "herdr", "tmux", "zellij"}


def ancestors() -> set[int]:
    out, pid = set(), os.getpid()
    while pid > 1:
        out.add(pid)
        try:
            stat = open(f"/proc/{pid}/stat").read()
            pid = int(stat[stat.rfind(")") + 2:].split()[1])
        except (OSError, ValueError, IndexError):
            break
    return out


def boot_time() -> float:
    for line in open("/proc/stat"):
        if line.startswith("btime "):
            return float(line.split()[1])
    return 0.0


def candidates(worktree: str) -> list[dict]:
    wt = os.path.realpath(worktree)
    git = os.path.join(wt, ".git")
    if not os.path.lexists(git):
        return []
    born = os.lstat(git).st_mtime
    hz = os.sysconf("SC_CLK_TCK")
    btime = boot_time()
    me, uid, skip = os.getpid(), os.getuid(), ancestors()
    out = []
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        pid = int(name)
        if pid in skip or pid == me:
            continue
        try:
            if os.stat(f"/proc/{pid}").st_uid != uid:
                continue
            cwd = os.path.realpath(os.readlink(f"/proc/{pid}/cwd"))
            stat = open(f"/proc/{pid}/stat").read()
            comm = stat[stat.find("(") + 1:stat.rfind(")")]
            started = btime + int(stat[stat.rfind(")") + 2:].split()[19]) / hz
            cmd = open(f"/proc/{pid}/cmdline", "rb").read().replace(b"\0", b" ").decode(errors="replace").strip()
        except (OSError, ValueError, IndexError):
            continue
        if not (cwd == wt or cwd.startswith(wt + os.sep)):
            continue
        if started < born or comm in NEVER:
            continue
        out.append({"pid": pid, "comm": comm, "cmd": cmd[:140], "age": int(time.time() - started)})
    return out


def alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.split("\n")[0])
        return 0 if argv else 2
    if argv[0] not in ("list", "stop") or len(argv) < 2:
        print("usage: errand-procs.py list|stop <worktree> [--grace N]", file=sys.stderr)
        return 2
    grace = 5.0
    if "--grace" in argv:
        grace = float(argv[argv.index("--grace") + 1])
    found = candidates(argv[1])
    for p in found:
        print(f"{'stop' if argv[0] == 'stop' else 'would stop'}  pid {p['pid']} ({p['cmd'] or p['comm']}), "
              f"running {p['age']} s in the worktree")
    if argv[0] == "list" or not found:
        if not found:
            print("nothing of the errand's is running in the worktree")
        return 0
    for p in found:
        try:
            os.kill(p["pid"], signal.SIGTERM)
        except OSError:
            pass
    end = time.time() + grace
    while time.time() < end and any(alive(p["pid"]) for p in found):
        time.sleep(0.2)
    for p in found:
        if alive(p["pid"]):
            try:
                os.kill(p["pid"], signal.SIGKILL)
                print(f"kill  pid {p['pid']} did not end on TERM within {grace:g} s")
            except OSError:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
