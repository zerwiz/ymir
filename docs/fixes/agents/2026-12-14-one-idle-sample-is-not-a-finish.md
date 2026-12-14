## agents · unversioned · 2026-12-14 — one idle sample is not a finish

### Why
`bin/agents/eindri-handoff.sh sweep` filed "finished without a terminal word" for a worker the first time its pane
read `idle`. Claude Code reads idle right after it is seated, between turns, and while it waits on a background
task. The tab reaper then counted that stub as the worker's report and closed live workers (problem P-0034; see
`docs/fixes/seat/2026-12-14-the-reaper-spares-live-workers.md`).

### What changed
- The first idle sample stamps `state/.handoff-idle/<id>`. Any working sample removes the stamp.
- The silent-finish stub is filed only when the pane has stayed idle for `EINDRI_SILENT_GRACE` (default 1800 s) and
  the errand's status record has not changed in that time either.
- A pane that is gone, or that reads `done`, is handled as before.
- The stub, and the review seat's "no verdict" file, now carry a `stub:` line. The audit never counts a stub as the
  worker's report.
- A stub's wake tells the helm that the worker went silent and that its seat is left open. So a worker silent for
  hours is handed to the helm and is not closed.

### Files
- `bin/agents/eindri-handoff.sh`
- `bin/gates/tests/test_review_seat_verdict.sh` (its seats are planted as idle past the grace)
