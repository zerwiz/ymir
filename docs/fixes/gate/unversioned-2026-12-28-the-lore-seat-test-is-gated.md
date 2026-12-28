## gate · unversioned · 2026-12-28 — the lore-seat test belongs to a gate

### Why

PR #1326 added `tests/test_lore_answer_all_seats.sh` without registering it in `bin/gates/checks.d/`, so
`every-test-runs` reported the test UNLISTED and the whole-tree gate stayed red.

### Files

- `bin/gates/checks.d/9394-lore-answer-all-seats.sh` — seats the lore-seat test as its own gate row.

## CHANGE LOG

- **2026-12-28** — gate: register `tests/test_lore_answer_all_seats.sh` in `bin/gates/checks.d/`.
