## gates · unversioned · 2026-11-28 — a read-only scan for shell that fails without saying so

### Why
A script that dies under `set -e` with no ERR trap, or carries on past a failed write, leaves the house looking idle.
Nothing measured how many scripts have those shapes. Two scripts were broken on `main` and no gate said so.

### What changed
`bin/gates/script-audit.py` reads every shell script and reports six shapes, ending with a marker and counts. It runs
nothing and changes nothing. It is a report, not yet a gate.

### Files
- `bin/gates/script-audit.py`
- `bin/gates/tests/test_script_audit.sh`
- `docs/features/script-audit.md`

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
