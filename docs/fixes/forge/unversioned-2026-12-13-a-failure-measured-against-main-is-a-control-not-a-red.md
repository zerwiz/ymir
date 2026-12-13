## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why
`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves its
test bites by running it against the base and reporting the failures THERE, and that line voided good
approvals (#1118, #1138) — while #1134's void stayed right, because there the two failures were at the
judged head.

The sparing is opt-in and shaped, so the rule fails closed. A **control** is either a fenced block whose
opening fence sits under a heading that *begins* `On main`, `On origin/main`, `On the base` or `Control`,
or a single line that begins `control:`. Neither may name the head, and a bare `control:` line spares
only itself, never a fence beneath it. Everything else is scanned exactly as before: prose that merely
mentions main — "rebased on main: 2 failed" — is a head result and still voids; a heading that only
mentions main (`## Main findings`) opens no control; an unclosed control fence proves nothing, so what it
held is scanned; a fence after a closed control is scanned afresh, the heading not carrying over; and a
scanner that faults falls back to scanning the raw report. The shape is written into the judge's brief
(`.agents/assets/templates/review-brief.template.md`, item 7) because a door that spares only what it can
recognise must say what it recognises.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`
- `.agents/assets/templates/review-brief.template.md`

### Proof

`bin/forge/tests/test_judge_merge.sh` gains nine cases. Run at the head it prints
`judge-merge: 113 passed, 0 failed`. The nine, by what they hold:

- a shaped control block does not void the approval, and a one-line `control:` is spared;
- prose naming main still voids, and a failure named at the head still voids;
- an unclosed control fence does not spare what follows, and a second block after a closed control is
  scanned;
- a heading that merely mentions main does not spare its lines;
- a control heading that names the head voids, and a `control:` line that names the head voids.

Run against main's `bin/forge/judge-merge.sh`, the same suite is `111 passed, 2 failed`: the two saving
cases fail exactly as #1118 and #1138 were voided — `the judge's own run output shows a failure
(11:test_hinge.sh: 5 passed, 8 failed ) — raw output beats the verdict`. The test bites.

## CHANGE LOG

- **2026-12-13** — written with the fix. The rule was then hardened over three judged rounds before it
  shipped — the prose-sparing escape (#1139), the unclosed fence and the heading carry-over (#1141), and
  the dead head guard with the silent scanner fault (#1143). Those rounds are folded into Why and Proof
  above, which state the rule and the counts once, as the head ships them.
