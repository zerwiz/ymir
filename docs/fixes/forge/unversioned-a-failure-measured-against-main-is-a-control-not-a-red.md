## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why
`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves its
test bites by running it against the base and reporting the failures THERE, and that line voided two
good approvals (#1118, #1138) — while #1134's void stayed right, because there the two failures were
at the judged head.

The rule is now shaped and fails closed: a **control** is a fenced block whose opening fence sits under
a heading that *begins* `On main` / `On origin/main` / `On the base` / `Control` (and that does not name
the head), or a line that begins `control:`. Everything else is scanned exactly as before, so prose
that merely mentions main — "rebased on main: 2 failed" — is a head result and still voids. An unclosed
fence proves nothing and is scanned. The shape is written into the judge's brief
(`.agents/assets/templates/review-brief.template.md`, item 7) because a door that spares only what it
can recognise must say what it recognises.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`
- `.agents/assets/templates/review-brief.template.md`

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

### Fourth pass (the judge's items on PR #1143)

- The head guard was dead: `HEAD_MENTION.match(prev)` anchors at column 0 and a heading always starts
  with `#`, so `## On main vs the head` was spared. It now uses `search()`, and a `control:` line is
  held to the same test — `control: at the judged head 2 failed` voids.
- A scanner that faults no longer spares anything: a non-zero exit falls back to scanning the raw
  report, so the rule fails closed even when the tool does not answer.
- The brief's item 7 said "a heading that names main or the base"; it now says exactly what the door
  spares and what it does not.

Two cases hold the head guard: a control heading naming the head voids, and a control line naming the
head voids. Suite: 113 passed, 0 failed.
