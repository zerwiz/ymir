# A control that names a branch, a PR or a sha is scanned, not spared

**Date:** 2026-12-13 · **Component:** forge · **Found by:** the judge of PR #1146, round 1.

## What broke

The void scan in `bin/forge/judge-merge.sh` spared a fenced block under a heading that began `Control`, and its head
guard knew only a few words (`head`, `this branch`). So head results escaped it: `## Control checks`, `## Control run on
the branch`, `## Control: the PR branch`, `## On main after rebasing the PR` and `control: the gather PR suite …` were
all spared, and an approval over a real red could merge. The comment above the scan also described shapes the code did
not spare (a fence under a `control:` line, a heading that merely names main).

## The fix

- The bare `Control` heading is no longer a control heading. Only a heading that begins `On main`, `On origin/main` or
  `On the base` opens a spared block.
- The head guard is now a class: head, branch, PR, pull request, rebase, gather, or a hex sha of 7 to 40 characters.
  A control heading or a `control:` line carrying any of them is scanned.
- The comment, brief item 7 (with its CHANGE LOG line) and the earlier fix note now say exactly what the code spares.

## Proof

`bin/forge/tests/test_judge_merge.sh` adds one case per shape the judge named, plus a gather heading, a pull-request
line and a sha line, each voiding, and an `On the base` control naming no head, still spared. 122 passed, 0 failed; on
the scan before this fix the eight head-ish shapes fail (114 passed, 8 failed).
