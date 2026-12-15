## apps · unversioned · 2026-12-15 — an app absent by choice is skip, not absent

### Why
Eir's `apps` surface read a seat's uninstalled-by-choice apps (nidavellir: himinbjorg, valaskjalf) as
absent faults instead of a clean skip.

### What changed
- `bin/apps/apps.py`: `check` and `preflight` return state `skip` with "absent by choice on this seat"
  when the app is not installed and `default_here(app)` is false; an app owed by default still reads
  `absent`.
- `bin/agents/eir-doctor.sh`: the `apps` detail hides healthy and skip rows.
- `bin/apps/tests/test_apps.py` proves both the skip and the owed-absent cases.

### Proving it
`python3 bin/apps/tests/test_apps.py`.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: absent-by-choice is skip in apps check/preflight and Eir detail.
