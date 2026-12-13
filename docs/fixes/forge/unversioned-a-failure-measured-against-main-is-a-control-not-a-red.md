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

### Second pass (the judge's two items on PR #1139)

The first draft spared any line that named the base, and the judge was right that it fails **open**:
"the suite on the branch rebased on main: 2 failed" and "not ok 4 - rebases on the base cleanly" are
head results and would have escaped the void. The sparing is now opt-in and shaped, never inferred from
prose:

- a **fenced block** whose opening fence sits under a heading naming main or the base (`## On main`), or
- a line that starts with `control:`.

Everything else is scanned exactly as before, so a head failure that happens to mention main still voids.
The judge is told the shape in `.agents/assets/templates/review-brief.template.md` (item 7), because a
door that spares only what it can recognise must say what it recognises.

Four cases cover it: a shaped block is spared, a one-line `control:` is spared, prose naming main still
voids, and a failure at the head still voids. Suite: 108 passed, 0 failed.

### Third pass (the judge's three items on PR #1141)

The shaped control still leaked in three places, each named by the judge and each now closed:

- an **unclosed** control fence spared the rest of the report — the block is now buffered and only
  spared when its closing fence arrives; at end of file an unclosed block is scanned;
- a fence after a **closed** control inherited the heading — the heading is reset when a block closes;
- `HEADING` matched any heading naming main anywhere (`## Main findings`, `## Head vs base`, a title) —
  it now matches only a heading that *begins* `On main` / `On origin/main` / `On the base` / `Control`,
  and never one that also names the head.

Three cases hold them: an unclosed fence does not spare what follows, a second block after a closed
control is scanned, and a heading that merely mentions main does not spare its lines. Suite: 111
passed, 0 failed.
