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

  tmp_sweep.py [--root /tmp] [--uid N] [--days 2] [--state DIR] [--proc /proc] [--threshold 80]
               [--max-gb 0] [--yes]

The house's temp SCRATCH also has a SIZE budget (plan 436, P-0091: 17 GB of a worker's state copies filled
a 63 GB RAM-backed /tmp). With --max-gb (or YMIR_TMP_MAX_GB, or config/builds.yaml `tmp_max_gb`) over 0, the bytes
of the same candidates are kept under the cap by removing them OLDEST FIRST — still never a held path, a running
errand's scratch, a foreign owner's file or another filesystem. The cap is on the scratch the house keeps here,
not on the whole filesystem: on a dev box /tmp is the root disk, and a filesystem-wide cap would reap every
candidate on every run.

Without --yes it reports what it WOULD remove and removes nothing. Exit: 0 under the inode threshold and the size
cap · 3 still at or over either after the sweep (the caller wakes the helm) · 2 usage.
Output (one TOON block): removed (or would-remove) entries, held entries kept, inode use before and after, then the
scratch's size before and after in MB and the cap.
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


def scratch_bytes(root: str, uid: int, dev: int) -> int:
    """The bytes the house's own temp scratch holds (the claude-<uid> tree + the known errand globs)."""
    total = 0
    tree = os.path.join(root, f"claude-{uid}")
    for base in [tree] + [os.path.join(root, n) for n in os.listdir(root)
                          if n != f"claude-{uid}" and any(fnmatch.fnmatchcase(n, g) for g in SCRATCH)]:
        if not os.path.isdir(base) or os.path.islink(base):
            continue
        try:
            if os.lstat(base).st_dev != dev:
                continue
        except OSError:
            continue
        total += tree_bytes(base)
    return total


def tree_bytes(path: str) -> int:
    total = 0
    for dirpath, dirs, files in os.walk(path, followlinks=False):
        for name in files:
            p = os.path.join(dirpath, name)
            try:
                st = os.lstat(p)
            except OSError:
                continue
            if not os.path.islink(p):
                total += st.st_size
    return total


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
    ap.add_argument("--max-gb", type=float, default=float(os.environ.get("YMIR_TMP_MAX_GB") or 0),
                    help="the temp filesystem's size cap in GiB (0 = off)")
    ap.add_argument("--yes", action="store_true")
    a = ap.parse_args()

    root = os.path.realpath(a.root)
    dev = os.lstat(root).st_dev
    cutoff = time.time() - a.days * 86400
    held = held_paths(a.proc)
    live = running_errands(a.state)
    before = inode_use(root)
    mb_before = scratch_bytes(root, a.uid, dev) / 1048576
    cap_bytes = int(a.max_gb * 1024 ** 3)
    removed = kept_held = kept_errand = 0
    size_removed = 0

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

    # 3. THE SIZE BUDGET (plan 436, P-0091): cap the scratch the house KEEPS here, oldest first — never the whole
    # filesystem, because on a dev box /tmp is the root disk and a filesystem-wide cap would reap every folder
    # on every run. Still never a held path and never a running errand's scratch.
    if cap_bytes > 0 and scratch_bytes(root, a.uid, dev) > cap_bytes:
        cands: list[tuple[float, str, bool, int]] = []
        if os.path.isdir(tree) and not os.path.islink(tree):
            for dirpath, dirs, files in os.walk(tree, topdown=False, followlinks=False):
                for name in files + [d for d in dirs if os.path.islink(os.path.join(dirpath, d))]:
                    p = os.path.join(dirpath, name)
                    try:
                        st = os.lstat(p)
                    except OSError:
                        continue
                    if not mine(st) or p in held:
                        continue
                    cands.append((st.st_mtime, p, False, st.st_size))
        for name in os.listdir(root):
            path = os.path.join(root, name)
            if name == f"claude-{a.uid}" or not any(fnmatch.fnmatchcase(name, g) for g in SCRATCH):
                continue
            try:
                st = os.lstat(path)
            except OSError:
                continue
            if not os.path.isdir(path) or os.path.islink(path) or not mine(st):
                continue
            if any(i and i in name for i in live) or is_held(path, held):
                continue
            cands.append((newest(path), path, True, tree_bytes(path)))
        cands.sort(key=lambda c: c[0])
        used = scratch_bytes(root, a.uid, dev)
        for _mt, path, is_dir, size in cands:
            if used <= cap_bytes:
                break
            if not a.yes:
                size_removed += 1
                used = max(0, used - size)
                continue
            try:
                if is_dir:
                    shutil.rmtree(path, ignore_errors=True)
                    if os.path.exists(path):
                        continue
                else:
                    os.unlink(path)
            except OSError:
                continue
            size_removed += 1
            used = max(0, used - size)

    after = inode_use(root)
    mb_after = scratch_bytes(root, a.uid, dev) / 1048576
    verb = "removed" if a.yes else "would_remove"
    print("tmp-sweep[1]{%s,kept_held,kept_running_errand,inode_pct_before,inode_pct_after,threshold,scratch_mb_before,scratch_mb_after,cap_mb,size_removed}:" % verb)
    print(f"  {removed},{kept_held},{kept_errand},{before:.1f},{after:.1f},{a.threshold:g},{mb_before:.0f},{mb_after:.0f},{a.max_gb * 1024:.0f},{size_removed}")
    over = after >= a.threshold or (cap_bytes > 0 and scratch_bytes(root, a.uid, dev) > cap_bytes)
    return 3 if over else 0


if __name__ == "__main__":
    sys.exit(main())
