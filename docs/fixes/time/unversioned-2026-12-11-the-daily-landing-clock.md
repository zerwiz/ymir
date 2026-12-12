# The daily landing clock

**Date:** 2026-12-11 · **Component:** time · **Found by:** plan 410, Part A item 3

## What broke

The landing section showed the backlog at every session start, and nothing acted on it. A finished errand with no
pull request could wait for weeks, and the count only grew (84 rows on the heart, 2026-12-10).

## The fix

This is the existing landing check, not a new timer: `bin/time/saga-land-warnings.sh --clock` runs
`bin/forge/landing_owed.py clock`. It looks at every errand that finished (`done` or `unproven`) more than 24 hours
ago and less than 14 days ago, and still has no OPEN or MERGED pull request. All of them go into ONE wake naming the
errand, its branch, why it is owed and `bin/forge/gather.sh <errand>`. Each errand is named once (plan 404) under
`<state>/landing/clock/`. An errand whose PR state GitHub did not answer is asked again on the next run and is never
named on a guess. Another seat's errand is left to that seat's clock. The cron row is in
`.agents/config/cron.yaml.example` (`09:25 bin/time/saga-land-warnings.sh --clock`).

## The test

`bin/forge/tests/test_landing_owed.sh` section 5: an errand finished 30 hours ago is named, one finished 2 hours ago
is not, a dry run wakes nobody, the second run does not ring again, an unread PR state is not named, and the
`--clock` door answers.

## CHANGE LOG

- 2026-12-11 — written with the fix (errand work-lands, plan 410 A3).
