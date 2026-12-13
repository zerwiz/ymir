## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why
`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves
its test bites by running it against the base and reporting the failures THERE ("against main's
code: 5 passed, 8 failed"), and that line voided two good approvals (#1118, #1138). The scan now
spares a line only when it carries an explicit control phrasing — the base's code, or a negative
control — and never when the line also names the head, names the branch, or says something was
rebased, merged or fetched. A line that names the head still voids, which is why #1134's void — two
tests failing AT the head — stays right; and a runner's own verdict (`FAIL`, `not ok`, `✖`,
`result: FAIL|RED`) is never spared at all, because plan 387 says raw output beats the verdict.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`

### Proof

- `bin/forge/tests/test_judge_merge.sh` gains seven cases. Two were the first shape: a failure count
  measured against main does **not** void the approval, and a failure named at the head still voids
  even when a base comparison sits beside it. Five more (judge of #1139) are the lines the first
  filter let through fail-open — `the suite on the branch rebased on main: 2 failed`,
  `merged with main and ran the gates: 3 failed`, `after a fresh fetch from origin/main: 1 failed`,
  `not ok 4 - rebases on the base cleanly` and `result: RED — conflicts with main, 2 failing` — and
  each asserts the void still fires.
- The suite is **111 passed, 0 failed**. On the code before this rework the five new cases fail with
  `the void failed open on: …`; before the first shape they failed with the message that killed
  #1118 and #1138 (`the judge's own run output shows a failure (… against main's code gave 5 passed,
  8 failed …)`).

## CHANGE LOG

- **2026-12-13** — written with the fix, after two approvals were lost to a negative control.
- **2026-12-13** — rework after the judge of #1139: the filter failed open, so only an explicit
  control phrasing spares a line now, raw runner verdicts are never spared, and the head pattern
  also keeps "the branch" and rebased/merged/fetched; five escaping lines became test cases.
  Source: the judge's items 1 and 2 on pull request #1139.
