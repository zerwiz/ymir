# time · 2026-12-15 — tests for the clock's last note and the doctor's owed split

Added to `bin/time/tests/test_nornir_mend.sh`:

- `nornir-cron-start.sh --last` gives `nornir-job-snotra-mail.sh` its own first output line
  (`snotra-mail: REFUSED ...`), not the retired `trello-due.sh` line.
- `nornir-job-doctor.sh` exits 1 when a `safe` surface is still broken and exits 0 with
  `state=owed` when only `ask`/`never` surfaces remain.

Proof: `bash bin/time/tests/test_nornir_mend.sh` — 7 passed, 0 failed.

The generated INDEX files for the touched folders were refreshed after the test edit.
