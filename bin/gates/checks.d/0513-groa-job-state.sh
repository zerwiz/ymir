#!/usr/bin/env bash
# groa-job-state — the Nornir update job runs in the scheduler's own environment (2026-12-14).
gate groa-job-state "the update job takes the state Nornir names (BROKK_STATE_OVERRIDE) and still refuses with none" \
     bash "$ROOT/bin/time/tests/test_groa_job_reads_scheduler_state.sh"
