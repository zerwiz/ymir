# One judge at a time, and the candidate's table

**Component:** forge · **Date:** 2026-12-25 · **Plan:** 429 · **Law:** RULES/59

**Symptom.** The night of 2026-12-14 judged 72 open PRs with a judge each. `bin/forge/judge_place.py plan` seated
as many judges as the governor found room for (up to 200), so the fleet read every PR at once, each one an uncached
Opus or Sonnet prompt.

**Cause.** Plan 407 gave the placement no ceiling but the machines' headroom. Plan 429 law 2 says one review seat,
capped at ONE judge at a time, because a candidate has one head and one judge.

**Fix.** `judge_place.py plan` takes a cap, `YMIR_JUDGE_CAP` (default 1; 0 leaves only the governor's room). A judge
already in flight (`--inflight`, which `review-watch.sh` now passes) or seated within the warm-up on any seat takes
the slot first. A dead judge frees it when its record ages out (`YMIR_JUDGE_MAX_AGE`). New:
`bin/forge/candidate-table.py` builds the per-machine table the one PR carries (one row per machine, one column per
app) and exits 1 while a machine has no row, is unreachable, answered for another head, or has a blank or red cell.

**Tests.** `bin/forge/tests/test_judge_place.sh` (the cap, the default, in-flight, warming; the older placement
proofs run with the cap off) · `bin/forge/tests/test_candidate_table.py`. Both are gated (`9329`, `9390`).

**Not changed.** The judge's model row (`forseti`) is the operator's, in his home's `config/agents.yaml`; this
change names no model. A T2 or security change still goes to the Allfather's seal (`merge-tier.py`).
