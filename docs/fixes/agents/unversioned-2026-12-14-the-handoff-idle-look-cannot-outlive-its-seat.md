## agents · unversioned · 2026-12-14 — the handoff idle look cannot outlive its seat

### Why

The judge on pull request 1207 found the new `.<id>.handoff-idle` marker was cleared only when a seat read working or
its silent finish was filed. It survived every other exit — a terminal word in the meta, a missing worktree or pane, a
deleted meta, and a close through `eindri-control.sh exit`. Because review ids are reused for every re-judgement, the
next seat of the same id met a marker older than 180 s and was filed as finished on its FIRST idle look (P-0034 again).

### What changed

- `bin/agents/eindri-handoff.sh` clears the marker wherever a seat stops being watched as idle: meta
  `done|failed|needs-decision`, missing worktree, missing pane, `mark_seat_done`, and a sweep of markers whose meta is
  gone. A marker stamped before the seat's `launched` seating time is ignored and the wait starts again.
- `bin/agents/eindri-control.sh` clears `.<id>.handoff-idle` beside `.<id>.idle-since` on every shelf at exit;
  `bin/seat/seat-reap.sh` clears it beside the idle grace on a working sample or retirement.
- `bin/agents/tests/test_handoff_two_looks.sh` proves: idle once → `seat_state=done` → re-seat the same id → the first
  idle look files nothing; a marker older than the seating is ignored. `tests/test_eindri_exit_worktree.sh` proves the
  exit clears both markers on every shelf.
