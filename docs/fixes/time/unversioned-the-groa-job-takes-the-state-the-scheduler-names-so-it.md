## time · unversioned · 2026-12-14 — the Gróa job takes the state the scheduler names, so it can run at all

### Why
`bin/time/nornir-job-groa-update.sh` refused with exit 3 under the Nornir clock — "no seat state named
(YMIR_STATE_DIR or XDG_STATE_HOME)" — because `bin/time/cron-run-job.sh` exports `BROKK_STATE_OVERRIDE`,
not either of those names. The updater job has therefore failed every scheduled run since that check
landed, silently, with rc=3.

### Files
- `bin/time/nornir-job-groa-update.sh`

### What changed

The state chain now reads `YMIR_STATE_DIR`, then `BROKK_STATE_OVERRIDE` — the name the scheduler itself sets —
then `XDG_STATE_HOME/ymir`, and refuses with exit 3 only when none is named. Nothing is guessed.

### Proof

- Before: `cron-run-job.sh <home> <state> <config> <root> bin/time/nornir-job-groa-update.sh` answered
  `nornir-groa: no seat state named ... — refusing rather than guessing` (exit 3), which is the cron alert.
- After: the same call answers the job's usage line, so the job runs under the clock.
