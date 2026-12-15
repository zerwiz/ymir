# time · 2026-12-15 — the clock reads a missing lock quietly and gives each row its own words

Two faults in the Nornir clock showed on the page:

- `nornir-cron-start.sh` read `brokk.lock` without checking it exists in `foreign_owner` and in
  the scheduler loop, printing `/home/.../brokk.lock: No such file or directory` to the job log
  (attributed to `nornir-job-eindri-liveness`). The `--last` reader also attributed the first
  non-`cron` line to whichever row was most recent, so the retired `trello-due.sh` output became
  the note for `nornir-job-snotra-mail.sh` and the snotra-mail row read as a Trello failure.
- Concurrent rows wrote their output into the shared log without a lock, so one row's `cron run`
  line could split another row's output from its `cron done` line.

### What changed

| file | change |
|---|---|
| `bin/time/nornir-cron-start.sh` | `foreign_owner` and the scheduler's lock wait check `[ -r "$lock" ]` before reading. A row's output and `cron done` line are appended as one block under `flock` on `$log.lock`. `--last` buffers the first non-`cron` line before each `cron done ... <cmd>` line and assigns it as that row's note; the old cross-row attribution is gone. |

Also on this branch, `nornir-job-doctor.sh` (see `docs/fixes/agents/`) and the two test files
that `check_platform.sh` flagged (`bin/forge/tests/test_local_ci.sh`,
`bin/seat/tests/test_worker_scope_reap.sh`) declare their `kill -9` lines with `# kill: <why>`,
so the NSR platform gate passes and `nornir-job-nsr-compliance.sh` can finish clean.

### Proof

```
bash .compliance/gates/check_platform.sh
bash bin/time/tests/test_clock_lock.sh
bash bin/time/tests/test_nornir_mend.sh
python3 tests/test_nornir_status.py
```

All passed; `--last` now reports `snotra-mail: REFUSED on <seat> — snotra-mail.enabled: off` for
`snotra-mail` instead of the retired `trello-due` line.
