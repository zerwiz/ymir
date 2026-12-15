# The nightly NSR compliance job is green on main (2026-12-15)

**What broke (plan 444, P-0150).** `bin/time/nornir-job-nsr-compliance.sh` failed `check_platform` on main because
two test scripts used `kill -9` without the `# kill:` reason the platform gate requires, which left `nornir` owed
on every seat.

### What changed

- Added the `# kill:` reason to the test-fixture `kill -9` lines in
  `bin/seat/tests/test_worker_scope_reap.sh` and `bin/forge/tests/test_local_ci.sh`.
- Added `bin/time/tests/test_nsr_compliance_job.sh`, wired in a gate, so the nightly job must exit 0 on main.

Test: `bin/time/tests/test_nsr_compliance_job.sh`.
