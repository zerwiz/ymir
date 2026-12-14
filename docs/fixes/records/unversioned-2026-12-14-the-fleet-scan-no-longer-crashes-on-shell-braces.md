## records · unversioned · 2026-12-14 — the fleet scan no longer crashes on the remote command's shell braces

### Why
The judge of #1148 (round 3) found that `REMOTE_CMD` holds literal shell braces (`low() { …; }`), so
`REMOTE_CMD.format(extra=…)` raised `ValueError: unexpected '{' in field name`: `projects.sh scan --fleet` and
`--seat` crashed before any remote seat was scanned or the ledger shipped. The test had filled the placeholder with
`replace()`, so it never ran the production path.

### What
One function, `remote_cmd(sizes)`, fills the single `{extra}` placeholder with `replace()`; `scan_remote()` and the
test both call it. The test now drives `scan_remote()` itself through a stub ssh (`COPIES_SSH`) that runs the command
on a stub seat with no `ionice`, with and without `--sizes`. No other `str.format()` remains on a shell string in the
file.

### Files
- `bin/records/project_copies.py`, `tests/test_project_ledger.sh`
- `docs/fixes/records/unversioned-2026-12-14-the-fleet-scan-no-longer-crashes-on-shell-braces.md`

### Verified
`bash tests/test_project_ledger.sh`: 85 passed, 0 failed; with the old `format()` line restored the new case is red
(84 passed, 1 failed).

## CHANGE LOG

- **2026-12-14** — opened (the heart's PR loop, on the judge's item).
