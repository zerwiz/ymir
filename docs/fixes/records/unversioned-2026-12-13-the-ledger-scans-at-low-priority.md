## records · unversioned · 2026-12-13 — the ledger scans at the lowest CPU and disk priority

### Why
The first live scan of a second machine ran while that machine sat at load 49 (other workers and a large rsync). A
scan walks every repository and measures sizes; it must never crowd a busy machine.

### What
The daily round (`bin/time/nornir-job-project-ledger.sh`) runs its scan and dry-run clean through
`bin/agents/build-nice.sh` (else `nice -n 19 ionice -c3`), and the fleet scan's remote command runs `projects.sh scan`
under `nice -n 19 ionice -c3`. The function wraps `timeout`, never the reverse (`timeout` cannot run a shell function).

### Files
- `bin/time/nornir-job-project-ledger.sh`, `bin/records/project_copies.py`
- `docs/fixes/records/unversioned-2026-12-13-the-ledger-scans-at-low-priority.md`

### Verified
`bash -n bin/time/nornir-job-project-ledger.sh` is clean; `bash tests/test_project_ledger.sh`: 62 passed, 0 failed.

## CHANGE LOG

- **2026-12-13** — opened.
