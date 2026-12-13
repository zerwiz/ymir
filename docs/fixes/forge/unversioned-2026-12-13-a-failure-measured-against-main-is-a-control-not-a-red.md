## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why

`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves its
test bites by running it against the base and reporting the failures THERE, and that line voided two
good approvals (`#1118`, `#1138`) — while `#1134`'s void stayed right, because there the two failures
were at the judged head.

The rule is now **marked, never inferred**: a control is a fenced block whose opening fence is exactly
```control, and that is the only thing spared. Six judge rounds proved no prose rule can be made safe —
every word list ("on main", "the base", "control") was beaten by an ordinary head sentence that happened
to contain it, and every heading rule by a heading that happened to mention main. Everything else is
scanned exactly as before, so prose that merely mentions main, a heading called `Control`, a plain
fence, and an unclosed ```control block all still void the approval. A scanner that cannot run falls
back to scanning the raw report, so the door never fails open on a tool error.

The shape is written into the judge's brief (`.agents/assets/templates/review-brief.template.md`, item
7), because a door that spares only what it can recognise must say what it recognises.

### Files

- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`
- `.agents/assets/templates/review-brief.template.md`

### Proof

`bin/forge/tests/test_judge_merge.sh` gains five cases, one per shape the door must tell apart:

- a ```control block is spared, and a plain fence is scanned;
- prose naming main still voids, and a heading called `Control` spares nothing;
- an unclosed ```control block does not spare what follows.

On the code before this change the first case fails with the exact message that killed `#1118` and
`#1138` (`the judge's own run output shows a failure (… against main's code gave 5 passed, 8 failed …)`).
The suite at this head is **109 passed, 0 failed**.

## CHANGE LOG

- **2026-12-13** — written across six judge rounds on PRs `#1139`, `#1141`, `#1143` and `#1144`: the
  rule went from sparing prose to sparing only shaped controls, and the note was folded to one pass so
  it describes the change as shipped rather than the road to it.
