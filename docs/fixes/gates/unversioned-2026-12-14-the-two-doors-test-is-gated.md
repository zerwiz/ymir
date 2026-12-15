## gates · unversioned · 2026-12-14 — the two-doors test runs in a gate, and the whole tree has room to finish

A test a pull request added ran in no gate, and the whole-tree job ran close enough to its 30-minute limit that a run
was cancelled and had to be repeated.

### What changed

- `bin/gates/checks.d/9351-home-state-doors.sh`: the gate now runs `bin/records/tests/test_home_state_doors.sh`.
- `.github/workflows/ymir-gates.yml`: `whole-tree` has 45 minutes. No check was removed or relaxed.
