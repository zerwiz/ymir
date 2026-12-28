## engine · unversioned · 2026-12-25 — a candidate reaches every machine by itself (plan 434, step 7)

**What was wrong.** Steps 1 to 6 kept a marked machine on the RULES/59 candidate, but marking was by hand. Round 1
reached three machines only because each arm holder flipped its own, the heart never joined, and a new branch waited
hours for someone to cut round 2. `gather.sh --candidate` marked this machine only and printed the line for the rest.

**The repair.** `bin/engine/candidate-follow.sh` is new.

- `enrol-fleet` (called by `gather.sh --candidate`) marks every other machine in the fleet registry over its own road,
  with `--from <the cutter>` (the cutter marks itself with the same `--from`), so its own tick records and sends its
  row too. A machine that cannot be marked is written down as `not-enrolled` and its arm holder is handed the by-hand
  line.
- `tick` is each machine's own loop (`@every:5` in the cron example): with a new marker head it builds and flips
  (`runtime-deploy.sh`), runs Eir, the contracts and the apps' checks, and sends its row back. It does nothing
  without a marker or when the head was already applied. A head is tried three times, then left alone. A call on the
  desk defers it.
- **App candidates enrol too.** `gather.sh --candidate` run against an app clone in the app registry writes the app id
  into the marker. Each machine's tick then installs that candidate with `apps.sh update <app> --ref <branch>` (or
  records `n/a` where the app is not installed), runs the checks, and puts the app's result in the row's `apps` map.
  The Ymir pin ignores an app-candidate marker and stays on main.
- `row-in` stores each machine's row in `candidate-table.py`'s JSON format under
  `state/runtime-candidate.rows/<branch>/<machine>.json`, and keeps the standing in `state/runtime-candidate.fleet`.
- `watch` pages a machine with no row an hour after it was marked (`runtime-candidate-silent`, `candidate-silent` rule
  in `alarm-tiers.yaml.example`). `page` returns its sender's status: a failed page leaves the machine unmarked, says
  `page-not-delivered`, and the next watch tries again.
- `fold` fetches the finished branches and the candidate into the pin before checking whether they are already in the
  candidate; the same set that failed is not retried for six hours, and a failed fold pages.
- `runtime-candidate.sh` gained `enrol --from`, `enrol --app` and `set`; Saga's head line now carries "fleet rows: N of M ok".

**Tests.** `bin/engine/tests/test_candidate_follow.sh` (three fake machines, a fake origin and fake roads, 53 checks:
the cutter's row, real fetch on fold, failed-page retry, JSON rows, an app candidate, the app marker's repo and a
failed checks row), `bin/forge/tests/test_candidate_table.py` (9 passed, including a `FAIL` state row with green
cells), `bin/notify/tests/test_alarm_tiers.sh` (50 passed), `.agents/tests/gather.test.sh` and
`bin/engine/tests/test_runtime_candidate.sh` (26 passed) still pass.

## CHANGE LOG

- **2026-12-25** — written with the change (plan 434 step 7, errand plan434-build).
- **2026-12-28** — rework of PR #1324: corrected the false claim that `apps.sh update` lacked `--ref`; wired app
  candidates and `apps.sh update --ref`; JSON rows; cutter `--from`; fold fetch; page retry. Source: judge report on
  head d877b8cc7f75.
- **2026-12-28** — gather-20261228-120815 (rework attempt 3): the body's test count now shows the current suite
  (53 candidate-follow checks, 9 candidate-table tests) instead of the first 47, so the body is current and the
  history stays here (RULES/06). Source: judge report at 09bafdae3.
