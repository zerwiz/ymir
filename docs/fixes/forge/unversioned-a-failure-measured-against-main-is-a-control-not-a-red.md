## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why
`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves
its test bites by running it against the base and reporting the failures THERE ("against main's
code: 5 passed, 8 failed"), and that line voided two good approvals (#1118, #1138). The scan now
drops a line that names the base and not the head; a line that names the head as well still voids,
which is why #1134's void — two tests failing AT the head — stays right.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`

### Proof

- `bin/forge/tests/test_judge_merge.sh` gains two cases: a failure count measured against main does
  **not** void the approval, and a failure named at the head still voids even when a base comparison
  sits beside it. On the code before the change the first case fails with the exact message that
  killed #1118 and #1138 (`the judge's own run output shows a failure (… against main's code gave 5
  passed, 8 failed …)`); the suite is 106 passed, 0 failed with it.

## CHANGE LOG

- **2026-12-13** — written with the fix, after two approvals were lost to a negative control.
