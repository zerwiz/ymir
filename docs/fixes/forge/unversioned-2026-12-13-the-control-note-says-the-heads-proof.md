## forge · unversioned · 2026-12-13 — the control note's Proof says the shipped head, and the door says what it spares

The judge of pull request 1144 found the note `unversioned-a-failure-measured-against-main-is-a-control-not-a-red.md`
(earlier item 3 on #1143, unanswered) false about the change it describes, and one sentence of the comment that
documents the door's sparing stale. Both are mended here, and the note is renamed to the
`unversioned-<date>-<slug>.md` shape every other forge note carries.

### What was wrong, and what the record says now

1. **The Proof counted an earlier head.** It said the suite "gains two cases" and stands at 106 passed; the head
   ships nine cases and `judge-merge: 113 passed, 0 failed`. The three pass sections that carried the interim
   counts (108, 111) sat in the CHANGE LOG as if they were the state of the change. They are folded into Why and
   Proof, which now state the rule and the counts once, as the head ships them, and one dated CHANGE LOG entry
   records the rounds as history, naming the pull request each round came from.
2. **The comment spared what the code does not.** The `verdict_void` header said a control is "a fenced block
   whose opening fence sits under a heading naming main or the base, or under a line that starts with
   `control:`". The code reads the second shape as a single line: a `control:` line is spared itself, when it does
   not name the head, and a fence beneath it is scanned. Measured on the shipped scanner: a report carrying
   `control: against main 8 failed` and then a fence holding `1 passed, 2 failed` still shows the failure, while
   the same block under `## On main` is spared. The header now says so, and so does the brief's item 7, which
   carried the same sentence.

### Files
- `docs/fixes/forge/unversioned-2026-12-13-a-failure-measured-against-main-is-a-control-not-a-red.md` — renamed,
  and its Proof, Why and CHANGE LOG rewritten.
- `bin/forge/judge-merge.sh` — the `verdict_void` comment only; no behaviour changed.
- `.agents/assets/templates/review-brief.template.md` — item 7's sentence says a `control:` line spares only that
  line.

### Test
- `bash bin/forge/tests/test_judge_merge.sh` → `judge-merge: 113 passed, 0 failed` at this head.
- The same suite run against main's `bin/forge/judge-merge.sh` → `111 passed, 2 failed`, the two saving cases
  failing with `the judge's own run output shows a failure (11:test_hinge.sh: 5 passed, 8 failed ) — raw output
  beats the verdict`.
