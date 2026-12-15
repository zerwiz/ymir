# A stale candidate marker pages

**What was wrong.** `bin/engine/runtime-candidate.sh check` raises its stale-marker alarm with
`--source runtime-candidate --severity HIGH --key runtime-candidate-stale`. No rule in
`alarm-tiers.yaml.example` matched it, so the tier fell to the default (`digest`) and the helm was never
woken for a machine left on a candidate nobody judged.

**The repair.** A `candidate-stale` page rule matches that source and key. The "machine did not answer" page
belongs to plan 434 step 7 (automatic enrolment), which is not built in this round, so it has no rule yet.

**Test.** `bin/notify/tests/test_alarm_tiers.sh` sends the line `runtime-candidate.sh` sends through the real
tier table, not a stubbed notify, and expects `page`.

## CHANGE LOG

- **2026-12-15** — Eindri (rework-1290): written with the change, on the judge's item 3 for pull request 1290.
