# A worker seat reads the house clock

**What was wrong.** `bin/time/nornir-status.sh` run from a worker seat showed this machine's own jobs as
`DARK … ran last ?` while the clock was running. The resolver asks its own seat with
`bin/time/nornir-cron-start.sh --last`, and a seat state dir was refused before the verb was read. `--status` was
refused the same way.

**The fix.** Reading is not scheduling: from a seat, `--status` and `--last` drop the seat's private dirs and read the
house's clock. Starting and stopping stay refused. A missing lock file no longer prints a shell error into a job's
output (the stderr redirect now comes before the input redirect).

**Proof.** `.agents/tests/nornir-seat-guard.test.sh`, four new cases; two of them failed before the change.
