# The update job reads the state Nornir's scheduler names

**2026-12-14.** When the Nornir Gróa job (`bin/time/nornir-job-groa-update.sh`) was first scheduled, a run by hand in
the scheduler's environment refused with exit 3: `no seat state named (YMIR_STATE_DIR or XDG_STATE_HOME)`. Nornir's
scheduler (`bin/time/nornir-cron-start.sh`) names the state for every job as `BROKK_STATE_OVERRIDE` and sets neither
of the two the job read, so every scheduled run would have refused and no seat would have updated itself.

## What changed

- The job takes `YMIR_STATE_DIR`, then `BROKK_STATE_OVERRIDE`, then `XDG_STATE_HOME/ymir`. With none set it still
  refuses (exit 3) rather than guessing a path.

## Proof

`bin/time/tests/test_groa_job_reads_scheduler_state.sh`, run by the gate row `0513-groa-job-state`: with only
`BROKK_STATE_OVERRIDE` set, a `--dry` run writes its brief there; with nothing set it exits 3. On main the first check
fails (exit 3).

## CHANGE LOG

- **2026-12-14** — written by the fleet loop on the heart. Source: the first hand run of the scheduled job.
