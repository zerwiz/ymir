# A receipt is not landed

**Date:** 2026-12-11 · **Component:** agents · **Found by:** plan 410, Part A item 1

## What broke

A worker finished, its push was refused or never made, it filed a report, and the helm answered `veil.sh received`.
The Veil's item turned RECEIVED and nothing said the work was still on one disk. Valaskjálf (plan 371) and Himinbjörg's
register row (plan 370) waited that way for fifteen days.

## The fix

A receipt now carries a landing duty. When `received` or `accepted` answers a report from `agent <errand>`, the Veil
reads that errand's report (the `## Record` block the terminal act writes) through the new
`bin/forge/landing_owed.py`. Commits on no remote, a refused push, a parked ref or a pushed branch no OPEN or MERGED pull
request carries is recorded as an `owed` event. The item's stage is then `OWED: PUSH`, not RECEIVED, and the answer
names the branch and the command that lands it (`bin/forge/gather.sh <errand>`). It stays open until a PR exists:
`veil.sh owed --check` asks GitHub again and closes each landed one, and `veil.sh landed <id> <pr-url>` closes one by
hand, but only when GitHub shows that PR OPEN or MERGED. A PR GitHub could not read is never called landed.

The session head names owed pushes first, above the wakes (`OWED PUSHES n — …`), from the ledger alone. The landing
section (`bin/time/saga-land-warnings.sh`) prints the `owed` rows before the branch rows. Where its single PR answer
shows the branch OPEN or MERGED, the row says so and gives the command that closes the item.

## The test

`bin/forge/tests/test_landing_owed.sh` (sections 1 to 3): owed readings, the receipt's stage and words, `--check`,
`--read-only`, `landed`, and the owed row first in the landing section. `bin/agents/tests/test_veil.sh` (26) and
`bin/time/tests/test_saga_land_warnings.sh` (18) still pass, and `saga-session-start.sh --check` fits (59 of 60 lines).

## CHANGE LOG

- 2026-12-11 — written with the fix (errand work-lands, plan 410 A1).
