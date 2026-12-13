## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why

`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves its
test bites by running it against the base and reporting the failures THERE, and that line voided two
good approvals (#1118, #1138) — while #1134's void stayed right, because there the two failures were
at the judged head.

### What changed

The rule is **shaped and fails closed**: a control is recognised by its shape, never inferred from
prose, and anything the door cannot recognise is scanned exactly as before.

A control is one of two shapes, and neither may name the head anywhere:

- a **fenced block** whose opening fence sits under a heading that *begins* `On main` /
  `On origin/main` / `On the base` / `Control` (any level, any words after it) — `## On main`,
  `## On origin/main`, `## On the base`, `## Control`; or
- a **line that begins `control:`** — `control: the same suite against main: 8 failed` — which stands
  alone and also opens a fenced block beneath it.

Everything else voids on its failure count, as before:

- prose that merely mentions main — "rebased on main: 2 failed" — is a head result;
- `## Main findings`, `## Head vs base` and a heading that merely mentions main are ordinary sections;
- an opener that names the head — `## On main vs the head`, `## Control: this branch`,
  `control: at the judged head 2 failed` — is a head result;
- an **unclosed** fence proves nothing: the block is buffered and scanned at end of file;
- the opener does not carry over to a fence after a closed control;
- a scanner that exits non-zero proves nothing: `judge-merge.sh` scans the **raw report** instead.

The shape is written into the judge's brief (`.agents/assets/templates/review-brief.template.md`,
item 7) because a door that spares only what it can recognise must say exactly what it recognises.

### Files

- `bin/forge/judge-merge.sh` — the control scanner in `verdict_void()`
- `bin/forge/tests/test_judge_merge.sh` — eleven control cases
- `.agents/assets/templates/review-brief.template.md` — item 7, the two shapes in full

### Proof

`bash bin/forge/tests/test_judge_merge.sh` → **115 passed, 0 failed** with this change, and
`bash -n bin/forge/judge-merge.sh` is clean.

The same suite run against the code at the head before this rework (`59a6fa5b219e`) is **111 passed,
4 failed** — exactly the four cases this rework adds, each proving the old scanner spared a **head**
failure:

```
FAIL a head-naming heading spared a head failure          (sealing[1]{…} — the approval merged)
FAIL a branch-naming Control heading spared a failure     (sealing[1]{…} — the approval merged)
FAIL a head-naming control line escaped the scan          (sealing[1]{…} — the approval merged)
FAIL a block under a control: line voided the approval    (VOID: 5 passed, 8 failed)
```

The first fix, before the shape, fails the other way: on the code of `main` the control case fails with
the exact message that killed #1118 and #1138 (`the judge's own run output shows a failure (… against
main's code gave 5 passed, 8 failed …)`).

## CHANGE LOG

- **2026-12-13** — forseti (the heart's PR loop), for the operator. Written with the first fix, after two
  approvals were lost to a negative control. Source: PR #1118, PR #1138; PR #1139.
- **2026-12-13** — forseti (the heart's PR loop), for the operator. The judge's two items on PR #1139: the
  first draft spared any line naming the base and failed **open** ("the suite on the branch rebased on
  main: 2 failed" would have escaped), so the sparing became opt-in and shaped. Four cases added.
  Source: the judge's verdict on PR #1139.
- **2026-12-13** — forseti (the heart's PR loop), for the operator. The judge's three items on PR #1141:
  an unclosed control fence spared the rest of the report (buffered now, scanned at end of file); a
  fence after a closed control inherited the heading (reset now); `HEADING` matched any heading naming
  main anywhere (only a heading that *begins* one of the four forms counts now). Three cases added.
  Source: the judge's verdict on PR #1141.
- **2026-12-13** — forseti (the heart's PR loop), for the operator. The judge's three items on PR #1143:
  the head check was `HEAD_MENTION.match`, anchored at column 0 while an opener always starts with `#`
  or the word `control:`, so it could never fire — it is `.search` now, and an opener naming the head
  anywhere is scanned; the `control:` branch spared its line with no head check (it has one, and a
  `control:` line now also opens the block beneath it, as the note and the brief always said); a
  scanner that exits non-zero now falls back to scanning the raw report. Four cases added (eleven in
  all). Item 2 of the same verdict: the brief's item 7 now states the two exact shapes and the openers
  that are read as head results. Item 3: the second and third passes are folded into the body above
  (RULES/06 §1), one dated entry per round here, the stale Proof replaced with the measured counts, and
  the file renamed from `unversioned-a-failure-measured-against-main-is-a-control-not-a-red.md` to the
  `unversioned-2026-12-13-<slug>.md` form the other forge notes carry. Source: the judge's verdict on
  PR #1143.
