## runtime · unversioned · 2026-12-14 — start records only the wakes it showed (plan 425)

### Why

The judge on #1172 found that `saga-wake-drain.sh start` could still drop wakes unseen. `start` runs `drain --full`,
and that drain records every wake it prints in `.wake-drained`. `start` then shows only the first `SAGA_DRAIN_SHOW` (8)
and acks those by id. The rest stayed in the record, so the next bare `ack` or `ack --all-read` consumed them. The
judge measured 31 queued, 8 shown, and a queue of 0 after a bare ack.

### What changed

- `bin/time/saga-wake-drain.sh` `start` cuts `.wake-drained` down to the ids it showed, before it acks them. It also
  drops `.wake-fmq-drained`, because `start` shows none of those lines. A session that does not hold the arm touches
  neither record.
- `bin/gates/checks/wake-drain-check.sh` has a case (d): 31 wakes, `start`, then a bare `ack` and `ack --all-read`.
  23 must stay queued after each.
- The control counts in `runtime/2026-12-14-the-drain-presents-before-it-consumes.md` and
  `records/2026-12-14-the-problem-register-has-one-door.md` now give the numbers the checks print.

### Proof

- `bash bin/gates/checks/wake-drain-check.sh`: 12 ok, `wake-drain-check: PASS`.
- Against main's drain, run from beside `bin/time/sol-lib.sh`: 11 of 12 fail, including both (d) cases.
- `bash bin/gates/checks/problem-register-check.sh` with `PROBLEM_DOOR=<a missing path>`: 11 of 12 fail. Against the
  door: 12 ok.
- `.agents/tests/saga-wake-drain-classes.test.sh`, `.agents/tests/saga-wake-drain-start.test.sh`,
  `bin/time/tests/test_wake_seq.sh` and `bin/time/tests/test_ack_holder.sh` pass.
