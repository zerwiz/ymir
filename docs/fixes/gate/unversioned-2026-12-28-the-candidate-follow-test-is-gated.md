## gate · unversioned · 2026-12-28 — the candidate-follow test belongs to a gate

### Why

PR #1324 added `bin/engine/tests/test_candidate_follow.sh` without registering it in `bin/gates/checks.d/`,
so `every-test-runs` reported the test UNLISTED and the whole-tree gate stayed red.

### Files

- `bin/gates/checks.d/9393-candidate-follow.sh` — seats the candidate-follow test as its own gate row.

## CHANGE LOG

- **2026-12-28** — gate: register `bin/engine/tests/test_candidate_follow.sh` in `bin/gates/checks.d/`.
