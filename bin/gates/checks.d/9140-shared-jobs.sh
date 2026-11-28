#!/usr/bin/env bash
# shared-jobs — a job across machines: pieces in the claims ledger, done only when checked (plan 386).
gate shared-jobs "a shared job's piece is done only when the receiver checked it, and a stall is told once" \
     bash "$ROOT/bin/fleet/tests/test_job.sh"
