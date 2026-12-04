#!/usr/bin/env -S python3 -I
# card:
#   id: tmp-sweep
#   does: remove old Claude Code task outputs and finished errand scratch folders from the temp directory, never what a live process holds
#   when: temp directory out of inodes; /tmp full; gcc cannot make a temp file; clean claude task outputs
#   run: bin/forge/housekeeping.sh tmp
#   effect: read, write
#   test: bin/forge/tests/test_tmp_sweep.sh
#   reason: housekeeping.sh clears worktrees and branches only; nothing cleared the temp directory
# end card
"""tmp_sweep.py — keep /tmp from running out of inodes (fault found 2026-12-04: 986,022 of 1,048,576 on the tmpfs).

The bulk was Claude Code's task outputs under <tmp>/claude-<uid> (never cleaned) and errand scratch folders.
This removes, and only these:

  * inside <tmp>/claude-<uid>: every file or link older than --days (default 2), then the folders it leaves empty;
  * known errand scratch folders directly under <tmp> (fm-<errand>, ymir-prove-*, ymir-scrub-*, ymir-storm.*,
    ymir-soak.*, errand-procs.*, ymir-*-test*, ymir-dispatch-roles*, ymir-arm-opt.*) whose newest file is older than --days.

It never removes anything a live process holds: a path that is some process's working directory, root, or open
descriptor (/proc/*/cwd, /proc/*/root, /proc/*/fd/*), or the parent of one. It never removes the scratch folder of a
running errand (a state record `<id>.status` whose last line is not terminal and whose id is in the folder's name).
It never follows a link, never crosses onto another filesystem and never touches what another user owns.

  tmp_sweep.py [--root /tmp] [--uid N] [--days 2] [--state DIR] [--proc /proc] [--threshold 80] [--yes]

Without --yes it reports what it WOULD remove and removes nothing. Exit: 0 inode use is under the threshold ·
3 it is at or over the threshold after the sweep (the caller wakes the helm) · 2 usage.
Output (one TOON block): removed (or would-remove) entries, held entries kept, inode use before and after.
"""
from __future__ import annotations

import argparse
import fnmatch
import os
import shutil
import sys
import time
from pathlib import Path

SCRATCH = ("fm-*", "ymir-prove-*", "ymir-scrub-*", "ymir-storm.*", "ymir-soak.*", "errand-procs.*",
           "ymir-*-test*", "ymir-dispatch-roles*", "ymir-arm-opt.*")
TERMINAL = ("done:", "failed:", "needs-decision:", "paused:")


def inode_use(root: str) -> float:
    st = os.statvfs(root)
    if not st.f_files:
        return 0.0
    return 100.0 * (st.f_files - st.f_ffree) / st.f_files


def held_paths(proc: str) -> set[str]:
    """Every path a live process stands in or has open."""
    held: set[str] = set()
    try:
        pids = [p for p in os.listdir(proc) if p.isdigit()]
    except OSError:
        return held
    for pid in pids:
        base = os.path.join(proc, pid)
        for link in ("cwd", "root"):
            try:
                held.add(os.readlink(os.path.join(base, link)))
            except OSError:
                pass
        try:
            for fd in os.listdir(os.path.join(base, "fd")):
                try:
                    held.add(os.readlink(os.path.join(base, "fd", fd)))
                except OSError:
                    pass
        except OSError:
            pass
    return {h for h in held if h.startswith("/")}


def is_held(path: str, held: set[str]) -> bool:
    prefix = path.rstrip("/") + "/"
    return path in held or any(h.startswith(prefix) for h in held)


def running_errands(state: str) -> list[str]:
    ids = []
    for f in Path(state).glob("*.status") if state else []:
        try:
            lines = f.read_text(errors="replace").strip().splitlines()
        except OSError:
            continue
        if lines and not lines[-1].startswith(TERMINAL):
            ids.append(f.name[: -len(".status")])
    return ids


def newest(path: str) -> float:
    best = os.lstat(path).st_mtime
    for dirpath, dirs, files in os.walk(path, followlinks=False):
        for name in dirs + files:
            try:
                best = max(best, os.lstat(os.path.join(dirpath, name)).st_mtime)
            except OSError:
                pass
    return best


def main() -> int:
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--root", default="/tmp")
    ap.add_argument("--uid", type=int, default=os.getuid())
    ap.add_argument("--days", type=float, default=2)
    ap.add_argument("--state", default="")
    ap.add_argument("--proc", default="/proc")
    ap.add_argument("--threshold", type=float, default=80)
    ap.add_argument("--yes", action="store_true")
    a = ap.parse_args()

    root = os.path.realpath(a.root)
    dev = os.lstat(root).st_dev
    cutoff = time.time() - a.days * 86400
    held = held_paths(a.proc)
    live = running_errands(a.state)
    before = inode_use(root)
    removed = kept_held = kept_errand = 0

    def mine(st: os.stat_result) -> bool:
        return st.st_uid == a.uid and st.st_dev == dev

    def drop_file(path: str, st: os.stat_result) -> None:
        nonlocal removed, kept_held
        if st.st_mtime >= cutoff or not mine(st):
            return
        if path in held:
            kept_held += 1
            return
        removed += 1
        if a.yes:
            try:
                os.unlink(path)
            except OSError:
                removed -= 1

    # 1. <tmp>/claude-<uid>: old files first, then the folders that are left empty
    tree = os.path.join(root, f"claude-{a.uid}")
    if os.path.isdir(tree) and not os.path.islink(tree):
        # a folder's age is read BEFORE its old files go: removing them stamps it with the present
        dir_mtime: dict[str, float] = {}
        for dirpath, _dirs, _files in os.walk(tree, followlinks=False):
            try:
                dir_mtime[dirpath] = os.lstat(dirpath).st_mtime
            except OSError:
                pass
        for dirpath, dirs, files in os.walk(tree, topdown=False, followlinks=False):
            for name in files + [d for d in dirs if os.path.islink(os.path.join(dirpath, d))]:
                p = os.path.join(dirpath, name)
                try:
                    drop_file(p, os.lstat(p))
                except OSError:
                    pass
            if dirpath == tree:
                continue
            try:
                st = os.lstat(dirpath)
            except OSError:
                continue
            if dir_mtime.get(dirpath, st.st_mtime) >= cutoff or not mine(st) or is_held(dirpath, held):
                continue
            if a.yes:
                try:
                    os.rmdir(dirpath)  # fails, harmlessly, when something is left inside
                    removed += 1
                except OSError:
                    pass
            else:
                removed += 1  # reported as it would stand once its old files are gone

    # 2. known errand scratch folders: whole, only when nothing in them is fresh, held or a running errand's
    for name in sorted(os.listdir(root)):
        path = os.path.join(root, name)
        if name == f"claude-{a.uid}" or not any(fnmatch.fnmatchcase(name, g) for g in SCRATCH):
            continue
        try:
            st = os.lstat(path)
        except OSError:
            continue
        if not os.path.isdir(path) or os.path.islink(path) or not mine(st):
            continue
        if any(i and i in name for i in live):
            kept_errand += 1
            continue
        if is_held(path, held):
            kept_held += 1
            continue
        if newest(path) >= cutoff:
            continue
        count = sum(len(d) + len(f) for _, d, f in os.walk(path, followlinks=False)) + 1
        removed += count
        if a.yes:
            shutil.rmtree(path, ignore_errors=True)

    after = inode_use(root)
    verb = "removed" if a.yes else "would_remove"
    print("tmp-sweep[1]{%s,kept_held,kept_running_errand,inode_pct_before,inode_pct_after,threshold}:" % verb)
    print(f"  {removed},{kept_held},{kept_errand},{before:.1f},{after:.1f},{a.threshold:g}")
    return 3 if after >= a.threshold else 0


if __name__ == "__main__":
    sys.exit(main())
