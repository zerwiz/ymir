## runtime · unversioned · 2026-12-14 — a finished worker is not a lost hand

### Why
A worker that reported and left stayed in the desk inventory, so the desk watch raised a CRITICAL "lost a hand to a
restart" for it, canary rounds most often (P-0082). `desk-inventory.sh lost` now skips a pane whose errand, named by
its worktree, has filed its report.

### Files
- `bin/seat/desk-inventory.sh`
- `bin/seat/tests/test_desk_finished_hand.sh`
