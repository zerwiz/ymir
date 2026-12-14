## agents · unversioned · 2026-12-14 — one idle sample is not a finish

### Why
`bin/agents/eindri-handoff.sh sweep` filed "finished without a terminal word" for a worker the first time its pane
read `idle`. Claude Code reads idle right after it is seated, between turns, and while it waits on a background
task. The tab reaper then counted that stub as the worker's report and closed live workers (problem P-0034; see
`docs/fixes/seat/2026-12-14-the-reaper-spares-live-workers.md`).

### What changed
- The idle wait itself is #1207's: a seat is filed only when it read idle at two looks `EINDRI_HANDOFF_IDLE_SECS`
  apart (default 180 s), marked in `state/.<id>.handoff-idle`. This branch first carried its own 1800 s grace; it was
  dropped when #1207 landed the same fix on main.
- A pane that is gone, or that reads `done`, is handled as before.
- The stub, and the review seat's "no verdict" file, now carry a `swept:` line. The audit never counts a stub as the
  worker's report.
- A stub's wake tells the helm that the worker went silent and that its seat is left open. So a worker silent for
  hours is handed to the helm and is not closed.

### Files
- `bin/agents/eindri-handoff.sh`
- `bin/gates/tests/test_review_seat_verdict.sh` (its seats are planted as idle past the grace)

- **2026-12-14** — the judge's two items on #1274: the idle stamp is cleared when a seat settles (done, failed, needs-decision, or a review with no verdict) and a stamp older than the seat's meta is ignored, so a re-seated id starts its grace afresh (that grace and its test were later replaced by #1207's idle look); the verdicts errand-open and resting are written into docs/features/the-seat-audit.md and the runtime skill.
- **2026-12-15** — the heart's PR loop: the branch's own idle grace (`idle_age`, `EINDRI_SILENT_GRACE`) was removed in
  favour of #1207's idle look on main; the `swept:` mark and the wake that leaves the seat open are kept.
