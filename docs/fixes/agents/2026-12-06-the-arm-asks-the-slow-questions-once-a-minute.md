# The arm asks the slow questions once a minute

**Date:** 2026-12-06 · **Component:** agents · **Found by:** box-watch, on two dev boxes

## What broke

The arm (`ymir-syn-watch.service`) runs a cycle every 5 seconds, and every cycle runs
`bin/agents/eindri-handoff.sh sweep`. That sweep asked two slow questions each time:
`eindri-liveness.sh sweep` (is every pane still a worker?) and `pr-seal.sh watch --quiet`
(is a PR ready to seal?). Measured on two dev boxes on 2026-12-06: the liveness sweep alone
took about 2 seconds and hundreds of forks, so the arm spent close to half of every cycle on
it. box-watch reported 1,300 to 2,700 new processes a second and 118-128 % of a core in the
arm's unit, all day. Its advice was to stop the unit, which would take the arm down.

## The fix

- `eindri-handoff.sh sweep` still scans the report and question shelves every cycle, so a
  filed report still becomes a wake within seconds.
- The liveness and seal questions run at most once per `EINDRI_SLOW_SWEEP_SECONDS`
  (default 60; `0` restores the old every-sweep behaviour). The last run is stamped in
  `$STATE/.handoff-slow.stamp`.
- Test: `bin/agents/tests/test_handoff_slow_throttle.sh` (fenced: fake doors count their
  calls in a temp tree).
