#!/usr/bin/env bash
# cron-run-job — a Nornir row runs the tree its clock runs, whatever a login profile exports (2026-12-12).
gate cron-run-job "a Nornir row runs the tree its clock runs, never the one a login profile names" \
     bash "$ROOT/bin/time/tests/test_cron_run_job.sh"
