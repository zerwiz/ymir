## forge · unversioned · 2026-12-13 — the control scan must fail closed

### Why
The shaped control scan in `bin/forge/judge-merge.sh` spared a fenced block under a heading naming
main or the base, and a line starting `control:`. Three escapes let a head failure hide behind it:

- **an unclosed fence** — a report that opened a control block and never closed it spared every line
  to the end of the file, so a head failure below it never reached the scan;
- **a closing fence that kept its heading** — the closing fence did not clear the heading it matched,
  so the next block in the report was spared by the same heading;
- **a heading that merely named main or the base** — the pattern matched any heading containing those
  words, so `## Main findings`, `## Head vs base` and `# Review of #7 against main` each spared their
  block, and a title is exactly where a reviewer states the head result.

The scan now fails closed on all three. The heading must **begin** with `On main`, `On the base` or
`Control`; a control heading or `control:` line that also names the head is scanned; the closing fence
clears its heading; and an unclosed fence hands its held lines back to the scan, because a missing
closing fence proves nothing. The scanner fails closed as well: if python exits non-zero the raw report
is scanned, never an empty string. What the door cannot recognise as a control it reads as a head
result.

The record for the change itself is
`docs/fixes/forge/unversioned-a-failure-measured-against-main-is-a-control-not-a-red.md`, which now
describes the shipped scanner rather than the refused first draft.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`
- `.agents/assets/templates/review-brief.template.md`

### Proof

- `bin/forge/tests/test_judge_merge.sh` (group `6c-bis`) gains one case per escape, each asserting the
  void fires and nothing merges: an unclosed control fence, a second block after a closed one,
  `## Main findings`, `## Head vs base`, `# Review of #7 against main`, a control heading naming the
  head, and a `control:` line naming the head. The four cases of the first shape still pass.
- `bash bin/forge/tests/test_judge_merge.sh` → **115 passed, 0 failed**.
- `bash bin/gates/guards.sh --base origin/main` → every changed-path ward PASS; the one finding is
  inherited from main and names no file this push touched.

## CHANGE LOG

- **2026-12-13** — written with the rework, after the judge of PR #1141 found the shaped scan failing
  open on three shapes.
