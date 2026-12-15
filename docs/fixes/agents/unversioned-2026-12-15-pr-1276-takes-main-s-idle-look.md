## agents · unversioned · 2026-12-15 — PR 1276 takes main's idle look

PR 1276 and #1207 both answered P-0034 (one idle sample is not a finish) in `bin/agents/eindri-handoff.sh`. #1207
merged first, with a 180 s two-look wait (`state/.<id>.handoff-idle`); PR 1276 carried its own 1800 s grace
(`state/.handoff-idle/<id>`, `idle_age`). After #1207 the branch conflicted, and keeping both would have run two
waits for one question.

### What changed

- The merge takes main's idle look. The branch's `idle_age`, `EINDRI_SILENT_GRACE` and its stamp folder are gone, and
  so is `bin/agents/tests/test_handoff_idle_stamp.sh`, which tested only that function.
- Kept from the branch: the `swept:` mark on the sweep's note, the wake that says the seat is left open, and the
  reaper that never closes a seat on such a note.
- `test_reaper_spares_live_workers.sh` reads main's mark; `test_review_seat_verdict.sh` takes main's
  `EINDRI_HANDOFF_IDLE_SECS=0`.

Test: reaper 13 ok / 0 failed; handoff two looks, sweep cost, review seat verdict 6/0, seat audit 35/0, exit worktree,
mocks scan: all pass.
