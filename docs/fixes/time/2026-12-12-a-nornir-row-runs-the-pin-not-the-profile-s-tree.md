## time · 2026-12-12 — a Nornir row runs the tree its clock runs, never the one a login profile names

### Why

The heart's clock reported `nornir-job-nsr-compliance.sh` red every night (`gates=5 passed=4 failed=1
check_platform`, 2026-12-10, 11 and 12). The same five gates passed when run on the heart's pin by hand.

The scheduler was started on the pin and exports `BROKK_ROOT_OVERRIDE=<the pin>`. But it runs every row with
`bash -lc`, so that a job finds the tools a person's shell finds. A login shell reads `~/.profile`, and the heart's
profile exports `BROKK_ROOT_OVERRIDE=$HOME/ymir` and `BROKK_HOME=$HOME/ymir`. That block was written by hand on
2026-11-06, before the pin existed. The profile won. Every row on the heart's clock ran against `~/ymir`, a working tree
standing on an old errand branch, not the pin.

On that tree, `check_platform` fails on `bin/seat/tests/test_errand_procs.sh`'s `kill -9`, which main declared on
2026-12-06 (`3483a1f68`). The nightly failure was true of the wrong tree.

### What changed

- New `bin/time/cron-run-job.sh`: it runs one row in a login shell, so the profile and its tools still load. After the
  profile, it re-asserts the scheduler's root, home, state and config, and returns to the clock's tree.
- `bin/time/nornir-cron-start.sh` runs every row through it. A scheduler started from an older tree that lacks the file
  keeps the plain login shell.
- New gate `cron-run-job`.

### Proof

`bin/time/tests/test_cron_run_job.sh` uses a scratch HOME whose `.profile` exports a stale root, other state and config,
and changes directory. The row still sees the clock's four values and runs in the clock's tree, the profile is still
read, its arguments arrive, and its exit code is returned. `test_cron_invalid`, `test_clock_lock` and `test_nornir_mend`
still pass.

### Left for the operator's seat

The heart's `~/.profile` still exports `BROKK_HOME` and `BROKK_ROOT_OVERRIDE` as `$HOME/ymir`, so an interactive shell
there still resolves the working tree. Pointing them at `$HOME/ymir-runtime` is the seat's own change.
