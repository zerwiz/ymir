## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why

`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves its
test bites by running it against the base and reporting the failures THERE, and that line voided two
good approvals (`#1118`, `#1138`) — while `#1134`'s void stayed right, because there the two failures
were at the judged head.

The rule is now shaped and **fails closed**: a control is a fenced block whose opening fence sits under
a heading that *begins* `On main`, `On origin/main` or `On the base`, or a single line that begins
`control:` (that line only). Neither may carry a head-ish word (head, branch, PR, pull request, rebase,
gather, or a hex sha); such a "control" may be a head result, so it is scanned. Everything else is
scanned exactly as before, so prose that merely mentions main — "rebased on main: 2 failed" — is a head
result and still voids. An unclosed fence proves nothing and is scanned. A scanner that cannot run
falls back to scanning the raw report, so the door never fails open on a tool error.

The shape is written into the judge's brief (`.agents/assets/templates/review-brief.template.md`, item
7), because a door that spares only what it can recognise must say what it recognises.

### Files

- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`
- `.agents/assets/templates/review-brief.template.md`

### Proof

`bin/forge/tests/test_judge_merge.sh` gains nine cases, one per escape found while this was forged:

- a shaped control block is spared, and a one-line `control:` is spared;
- prose naming main still voids, and a failure at the head still voids;
- an unclosed control fence does not spare what follows;
- a second block after a closed control is scanned;
- a heading that merely mentions main (`## Main findings`) does not spare its lines;
- a control heading that names the head voids, and a `control:` line that names the head voids.

On the code before this change the first two fail with the exact message that killed `#1118` and
`#1138` (`the judge's own run output shows a failure (… against main's code gave 5 passed, 8 failed …)`).
The suite at this head is **113 passed, 0 failed**.

## CHANGE LOG

- **2026-12-13** — written across four judge rounds on PRs `#1139`, `#1141`, `#1143` and `#1144`: the
  rule went from sparing prose to sparing only shaped controls, and the note was folded to one pass so
  it describes the change as shipped rather than the road to it.
- **2026-12-13** — the heart, from #1146's judge (round 1): the bare `Control` heading is gone and the
  head guard became a head-ish word class; the shape above says so.
