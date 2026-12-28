## engine · unversioned · 2026-12-25 — a candidate reaches every machine by itself (plan 434, step 7)

**What was wrong.** Steps 1 to 6 kept a marked machine on the RULES/59 candidate, but marking was by hand. Round 1
reached three machines only because each arm holder flipped its own, the heart never joined, and a new branch waited
hours for someone to cut round 2. `gather.sh --candidate` marked this machine only and printed the line for the rest.

**The repair.** `bin/engine/candidate-follow.sh` is new.

- `enrol-fleet` (called by `gather.sh --candidate`) marks every other machine in the fleet registry over its own road,
  with `--from <the cutter>`. A machine that cannot be marked is written down as `not-enrolled` and its arm holder is
  handed the by-hand line.
- `tick` is each machine's own loop (`@every:5` in the cron example): with a new marker head it builds and flips
  (`runtime-deploy.sh`), runs Eir, the contracts and the apps' checks, and sends its row back. It does nothing
  without a marker or when the head was already applied. A head is tried three times, then left alone. A call on the
  desk defers it.
- `row-in` and the ledger `state/runtime-candidate.fleet` keep each machine's newest standing on the cutter.
- `watch` pages a machine with no row an hour after it was marked (`runtime-candidate-silent`, new `candidate-silent`
  rule in `alarm-tiers.yaml.example`).
- `fold` gathers finished errand branches that waited two hours outside the candidate into the next candidate; the same
  set that failed is not retried for six hours, and a failed fold pages.
- `runtime-candidate.sh` gained `enrol --from` and `set`; Saga's head line now carries "fleet rows: N of M ok".

**Not covered.** An app's own candidate: `apps.sh update` has no `--ref` yet, so only Ymir's candidate is followed.

**Test.** `bin/engine/tests/test_candidate_follow.sh` (three fake machines, a fake origin and fake roads, 38 checks),
`bin/notify/tests/test_alarm_tiers.sh` (the two new page keys), `.agents/tests/gather.test.sh` and
`bin/engine/tests/test_runtime_candidate.sh` still pass.
