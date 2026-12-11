# A refused push says so in its first line, and the arm is woken with the branch

**Date:** 2026-12-11 · **Component:** forge · **Found by:** plan 410, Part A item 2

## What broke

When the pre-push hook refused a worker's push, the refusal printed a timing table first and the reason last. The
worker then wrote about it in a report body, where a receipt walked past it. Nobody was woken with the branch.
utgard-picture-judge-2's finished work waited 20 hours like that (plan 410 CHANGE LOG, 2026-12-11).

## The fix

- `.githooks/pre-push`: `refuse()` now prints `PUSH REFUSED: <branch> — <reason>` as its first line. For a worker
  branch (`eindri/`, `agent/`, `claude/`) it calls `bin/forge/landing_owed.py refused`. That records the refusal under
  `<state>/landing/refused/<errand>.json` and queues one wake to the arm naming the branch, its tip and the command
  that lands it. It wakes once per branch and tip (plan 404), so a retried push does not ring again. A parked push
  (`refs/parked/*`) is survival, not delivery, and is not recorded. The verdict never changes: the push is refused
  either way. `YMIR_PUSH_REFUSED_WAKE=off` records nothing.
- `bin/agents/eindri-acclaim.sh`: when such a refusal stands and the branch has not reached the remote since,
  the terminal line opens with `PUSH REFUSED: <branch> — <why>`. So the report's first line, the wake and the Veil
  item all say it (`landing_owed.py first-line`).
- `.agents/assets/agents/eindri-core.md`: the fixed core tells every worker the rule.

## The test

`bin/forge/tests/test_landing_owed.sh` section 4 runs the real hook in a fixture whose branch guard refuses. It
checks the first line, one wake, no second wake at the same tip, the record, and the line when the branch was pushed
since. `bin/agents/tests/test_acclaim_pr_close.py` (18) proves that the report's first line carries the refusal, and
`bin/gates/checks/push-road.test.sh` (10) still passes.

## CHANGE LOG

- 2026-12-11 — written with the fix (errand work-lands, plan 410 A2).
