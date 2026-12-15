#!/usr/bin/env bash
# nsr-compliance-job — the nightly NSR compliance job exits 0 on main (plan 444, P-0150).
gate nsr-compliance-job "the nightly NSR compliance job runs clean on main" \
     bash "$ROOT/bin/time/tests/test_nsr_compliance_job.sh"
