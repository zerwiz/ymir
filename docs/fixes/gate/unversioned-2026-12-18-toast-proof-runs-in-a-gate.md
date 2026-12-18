## gate · unversioned · 2026-12-18 — the toast proof now runs in a gate

### Why
The whole-tree gate refused PR 1300: `every-test-runs` says every live test belongs to exactly one gate, and the new
`bin/notify/tests/test_toast_plain_and_portable.sh` belonged to none.

### What changed
`bin/gates/checks.d/9386-toast-plain-and-portable.sh` runs that test as the gate `toast-plain-and-portable`.
`bin/gates/tests/test_every_test_runs.sh` now reports 0 unlisted tests.

### Files
- `bin/gates/checks.d/9386-toast-plain-and-portable.sh`
- `docs/fixes/notify/unversioned-2026-12-18-toasts-readable-clickable-portable.md`
