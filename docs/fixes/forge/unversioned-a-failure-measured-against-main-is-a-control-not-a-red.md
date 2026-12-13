## forge · unversioned · 2026-12-13 — a failure measured against main is a control, not a red

### Why
`bin/forge/judge-merge.sh` voids an APPROVE whose report carries any failure count. A judge proves
its test bites by running it against the base and reporting the failures THERE ("against main's
code: 5 passed, 8 failed"), and that line voided two good approvals (#1118, #1138). The scan must
therefore know a control from a head result, and it must **fail closed**: an unrecognised control
costs a judge one rework, while a spared head failure merges a red run.

The sparing is therefore opt-in and shaped, never inferred from prose:

- a **fenced block** whose opening fence sits under a heading that BEGINS `On main`, `On the base` or
  `Control` (`## On main — the control`), or
- a line that starts with `control:`.

Everything else is a head claim and voids: prose that merely mentions main ("rebased on main: 2
failed"), a heading that names main anywhere (`## Main findings`, `## Head vs base`, `# Review of #7
against main`), and a control heading or line that also names the head. Three escapes found in the
first draft of the shaped scanner are closed too, each failing closed: an **unclosed fence** spares
nothing — what it held is scanned, because a missing closing fence proves nothing; a **closing fence
clears its heading**, so the next block is not spared by it; and the heading must **begin** with the
control words rather than mention them. A scanner that cannot run fails closed the same way: on a
non-zero exit the raw report is scanned, never an empty one. #1134's void — two tests failing AT the head — stays right.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`
- `.agents/assets/templates/review-brief.template.md`

### Proof

- `bin/forge/tests/test_judge_merge.sh` gains eleven cases in the `6c-bis` group, one per shape and one
  per escape: a shaped block is spared, a one-line `control:` is spared, prose naming main still
  voids, a failure named at the head still voids, an unclosed fence is scanned to the end of the
  report, a block following a closed control block is scanned, `## Main findings`, `## Head vs base`
  and `# Review of #7 against main` spare nothing, and a control heading or `control:` line that names
  the head is a head claim. Every void case asserts that nothing merged and that the door said `raw
  output beats the verdict`; every spared case asserts a merge.
- Suite: `bash bin/forge/tests/test_judge_merge.sh` → 115 passed, 0 failed.
- The judge is told the shape in `.agents/assets/templates/review-brief.template.md` (item 7), because
  a door that spares only what it can recognise must say what it recognises.

## CHANGE LOG

- **2026-12-13** — first pass: written with the fix, after two approvals were lost to a negative control.
- **2026-12-13** — second pass (the judge's two items on PR #1139): the prose-based sparing was replaced
  by the shaped block and the `control:` line, and the brief was told the shape.
- **2026-12-13** — third pass (the judge's three items on PR #1141): the shaped scanner was closed against
  its three escapes — an unclosed fence, a closing fence that kept its heading, and a heading matching
  main or base anywhere — each with its own test; this note now describes the shipped scanner instead of
  the refused first draft, and the second pass is folded into the body (RULES/06).
