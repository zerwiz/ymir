## gate · unversioned · 2026-12-18 — the screen suite now runs in a gate

### Why
The whole-tree gate refused PR 1303: `every-test-runs` says every live test belongs to exactly one gate, and the new
`bin/desktop/tests/test_screen_suite.sh` belonged to none.

### What changed
`bin/gates/checks.d/9387-screen-suite.sh` runs that test as the gate `screen-suite`.
`bin/gates/tests/test_every_test_runs.sh` now reports 0 unlisted tests.

### Files
- `bin/gates/checks.d/9387-screen-suite.sh`
- `bin/desktop/tests/test_screen_suite.sh`
- `docs/fixes/desktop/2026-12-18-the-desktop-suite-both-operating-systems.md`
