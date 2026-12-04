# forge · 2026-12-03 — the reaper reads the seat's own shelf, a fresh main, and a squash by content

## Files

- `bin/forge/worktree-reap.py` — 1.1.0: the seat's own status shelf, one fetch of the default branch per repository, and a content check for squash merges
- `tests/test_worktree_reap.py` — three new fenced cases, and `XDG_STATE_HOME` fenced for every case

## Why

The shared seat folder that every release checkout links its `.yggdrasil` to held 174 seats and
12 GB, and `bin/seat/seat-reap.sh --sweep` (which runs this reaper) removed none of them. The dry
run named three blind spots:

1. **The seat's own shelf was never read.** `bin/seat/herdr-run.sh` gives every seat its own state
   directory, `$XDG_STATE_HOME/ymir/seats/<errand>/`, and the errand writes `<errand>.status` there.
   The reaper looked only in the home's `state/`, the repository's `state/` and the pin's `state/`,
   so 98 closed errands read `keep:no-record` for ever.
2. **A release checkout is never fetched.** Its `origin/main` stood up to a week behind GitHub, so
   work merged since then read as unlanded.
3. **A squash merge of more than one commit is not seen.** `git cherry` matches patch by patch; a
   squash of several commits matches none of them, so a merged pull request still read unmerged.

## Fix

- `errand_status` also reads `<errand>.status` on the errand's own seat shelf.
- `landed` fetches the repository's default branch once per sweep before it judges
  (`YMIR_WORKTREE_FETCH=off` skips the fetch when offline).
- `landed` asks by content when the commit and patch checks fail: when `git merge-tree --write-tree`
  of the default branch and the tree's HEAD gives back the default branch's own tree, the work is
  already there, and the tree reads `merged`.

Nothing else changed: a dirty tree is still only named, a branch is still never deleted, and
`git worktree remove` still runs without `--force`.

## Proof

- `python3 -m unittest tests.test_worktree_reap`: 14 cases pass. The three new cases fail on the
  1.0.0 reaper and pass on 1.1.0.
- On the machine where the fault was measured, the dry run (`worktree-reap.py sweep --all`) moved
  72 of the shared seats from `keep:no-record` or `keep:done-unlanded` to `reap:done-merged`.
