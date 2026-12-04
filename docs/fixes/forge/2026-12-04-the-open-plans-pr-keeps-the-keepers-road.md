# The open-plans PR keeps the keeper's road, and its gates and records are made true

**Date:** 2026-12-04 · **Component:** forge (the judge's merge door, the permissions reader, the registers)

## What was wrong

The judge's seven items on head `709bc033a2a6` of the open-plans pull request:

1. `bin/INDEX.md` still carried the old legend ("a stub to the new home"), so the mocks-vocabulary gate was red.
2. `bin/fleet/INDEX.md` pulled "no forwarding stub may exec its own path" from a test header into the compliance
   `mocks` scan.
3. The legend's fix note claimed a tree that was not yet true.
4. `bin/collab/INDEX.md` carried a stale disposition row.
5. The new keeper case in `test_judge_merge.sh` was red behind the inherited fake, while the body said it passed.
6. With a permissions file that set no stage, a project fell to `stable` → `click`: the heart would stop merging it,
   against the fleet's standing merge rule. The body and the forge note described a live file that does not exist.
7. The new `syn` row of `bin/seat/seat-reap.sh` had no test.

## The change

1, 2, 4. The registers are regenerated; the test header says "shim".
3. A dated correction is appended to the legend's note.
5. The keeper case asserts the door's decision (the rule gate passes; nothing settled or posted as click/never).
6. `permissions.py` falls back to `dev` (`keeper`, "today's road") when no stage is set; the example ships
   `merge.default_stage: dev`; `merge` is recorded as read by `bin/forge/judge-merge.sh`. The forge note carries a
   dated correction; the feature page says the same.
7. `test_seat_reap.sh` §6: no heartbeat → `unknown`, an hour-old one → `DOWN`, a fresh one → silent.

## Proof

`test_judge_merge.sh` 57 passed / 18 failed (main 50/18, all 18 the inherited tier fake; the keeper case turns red when
the door refuses keeper). `test_permissions.sh` green. `test_seat_reap.sh` 73 ok / 0 fail.
`.agents/tests/mocks-scan.test.sh` and the compliance `mocks` row clean.
