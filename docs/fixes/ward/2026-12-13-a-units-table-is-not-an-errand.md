# A unit's own table is not an errand, and the queue-warden no longer wears an errand's name

**Date:** 2026-12-13 · **Component:** ward (`bin/ward/trouble.py`, `bin/ward/tests/test_trouble.sh`), forge
(`bin/forge/queue-warden.sh`, `bin/gates/tests/test_queue_warden.sh`, `docs/features/queue-warden.md`)

## What was wrong

`queue-warden` was two things with one name. The timer unit (`bin/forge/queue-warden.sh run`) rewrote
`state/queue-warden.status` with its pass table (`stamp<TAB>…`, `merges<TAB>0`) every pass. The same name was
also the record of a 32-day-old errand called queue-warden, whose `queue-warden.meta` names pane `wV:p1`,
gone for weeks. Every reader finds an errand as `<id>.meta` beside `<id>.status`. So the trouble panel's
`errands` row read the unit's fresh table as the errand's claim, saw no agent in `wV:p1`, and called it
**dead**, turning the panel red. Closing the record by hand did not hold: the next pass rewrote the status,
and the `resolved:` line was gone. (The liveness sweep already skips a line that is not a claim. It got that
rule earlier on 2026-12-13, but the panel did not.)

## What changed

- **The unit writes its own name.** The pass goes to `state/queue-warden.pass`. Nothing in the warden writes
  `queue-warden.status` any more. The old file is left alone, because it belongs to the old errand. The
  warden's features are unchanged, and the feature page names the new file.
- **The panel judges claims only.** `sig_errands` skips a record whose last status line is not a claim
  (`<word>: …` with the same words as `bin/agents/eindri-liveness.sh`). A unit's table, a stamp line or a
  `key<TAB>value` row claims nothing, so no errand stands behind it.

## Proof

- `bash bin/ward/tests/test_trouble.sh`: all passed. The new planted case (an old errand's meta naming a gone
  pane, plus a unit's table as its status) fails on main with `unitname dead (no agent in wV:p1)`.
- `bash bin/gates/tests/test_queue_warden.sh`: 48 pass, 1 fail. The two new checks (the pass is
  `queue-warden.pass`; nothing writes `queue-warden.status`) fail on main. The one failure is `--pr is
  accepted`, which needs GitHub: on this machine `gh auth status` could not reach it. It fails on main too.
