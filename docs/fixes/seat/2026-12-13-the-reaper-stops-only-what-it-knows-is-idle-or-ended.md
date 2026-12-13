# The reaper stops only what it knows is idle, and links only a worker's own worktree

**Date:** 2026-12-13 · **Component:** seat · **Found by:** the judge of PR #1140, round 1.

## What broke

Two faults in `bin/seat/errand-procs.py scopes`, both able to stop processes that someone still needs:

1. **Unknown read as idle.** Only a pane herdr reported `working` protected a scope. A record with no pane (every
   `agent-run` scope), a pane herdr never lists (the tmux road), and an agents file that was missing, empty or
   unreadable (herdr not answering, or `seat-reap.sh` on a host without herdr) all fell to the idle clock. After
   `YMIR_REAP_IDLE_SECS` the reaper stopped the browsers and shell tool commands of a worker that was still working.
2. **The worktree link trusted any checkout.** A record's `cwd` with a `.git` of any kind was taken as the worker's
   worktree. `agent-run.sh` recorded the caller's directory, often the primary checkout or the pin, so when such a run
   ended, an orphan or browser started from that tree by anyone else was stopped.

## The fix

- `pane_status` returns `None` when the agents file cannot be read. IDLE now needs a positive not-working status
  (`idle` or `done`) for a pane herdr actually listed. Every other case is a new verdict, `unknown`, and is left
  untouched with the reason named. ENDED is unchanged.
- The worktree link takes only a linked worktree: its `.git` must be a file. A `.git` directory (a primary checkout,
  the pin) is never linked.
- `agent-run.sh` passes `--cwd` to its scope: the directory when it is a linked worktree, else `/`, which links
  nothing.

## Proof

`bin/seat/tests/test_worker_scope_reap.sh` adds five unknown cases (no pane, a tmux pane, an empty, an unreadable and
a missing agents file), each left running at idle 0, and a worker whose record names a `.git` directory, whose later
orphan browser survives its end. 29 checks pass; on the old `errand-procs.py` seven fail.
