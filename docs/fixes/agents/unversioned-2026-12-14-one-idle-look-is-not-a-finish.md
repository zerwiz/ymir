## agents · unversioned · 2026-12-14 — one idle look is not a finish

The handoff sweep filed a worker as "finished without a terminal word" on a single idle reading of its pane: one seat
was swept seconds after it was seated, another while it was working.

### What changed

- `bin/agents/eindri-handoff.sh` judges a silent seat only when it read idle on an earlier sweep too, at least
  `EINDRI_HANDOFF_IDLE_SECS` (180) before. A seat seen working forgets the earlier reading. `0` judges at once.

Test: `bin/agents/tests/test_handoff_two_looks.sh` (fails on the code before). The sweep-cost and review-verdict tests
set the wait to 0, since they prove something else.

### Rework (2026-12-14, rework-1207-e362e1a)

- The `.<id>.handoff-idle` look is now cleared wherever a seat stops being watched as idle: when its meta reads
  `done|failed|needs-decision`, when its worktree or pane is missing, when `mark_seat_done` files it, on a working
  sample in `seat-reap.sh`, and on a close through `eindri-control.sh exit` (every shelf, beside `.idle-since`).
  A marker whose meta was deleted is swept away.
- A marker stamped before the seat's `launched` seating time is ignored and the wait starts again, so a reused id
  (review ids are reused for every re-judgement) cannot meet a stale second look.
- `test_handoff_two_looks.sh` now proves: idle once → terminal word → re-seat the same id → the first idle look files
  nothing, and a marker older than the seating is ignored.
