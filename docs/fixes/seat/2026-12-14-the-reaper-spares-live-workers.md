## seat · unversioned · 2026-12-14 — the reaper spares live workers

### Why
The tab reaper closed live workers that had done nothing yet. On one machine, five workers in a row were closed
minutes after they were seated (problem P-0034). The chain:

1. A worker's pane read `idle` for one sample. Claude Code reads idle right after it is seated, between turns, and
   while it waits on a background task.
2. The arm's handoff sweep filed a stub on the report shelf: "finished without a terminal word".
3. `bin/seat/seat-audit.sh` counted any file on the shelf as the worker's report. A worker with no commits and that
   stub read `recon-with-report`.
4. `bin/seat/seat-reap.sh` closes every `recon-with-report` pane, so it closed the worker's tab.

### What changed
- `seat-audit.sh` skips a stub when it looks for a report. A stub is a file with `swept:` in its head, or one of the
  sweep's two titles (for stubs filed before the mark).
- A pane that would read `landed` or `recon-with-report` reads `errand-open` instead when its errand record's last
  word is not terminal (`done`, `failed`, `accepted`, `returned`, `closed`).
- With no errand record, a pane whose harness wrote its session file within `SEAT_AUDIT_IDLE_GRACE` (default
  1800 s) reads `resting`.
- The reaper closes only `landed` and `recon-with-report`, so neither new verdict is closed. A landed seat, or one
  whose record says `done` with a real report, is still reaped.
- `herdr-agents.py --sessions` prints each pane's session file, which the audit reads for that grace.

### Files
- `bin/seat/seat-audit.sh`
- `bin/seat/herdr-agents.py`
- `bin/seat/tests/test_reaper_spares_live_workers.sh`
