# The slow-well-write proof runs in a sealed worktree, never skipping there

**Date:** 2026-12-10 · **Component:** extensions (plan 405, F10 — the review's item 3 of 3)

## What was wrong

`.agents/tests/ymir-well-observe-timeout.test.sh` skipped whenever `$ROOT/.pi/extensions/ymir-well.ts` was absent. Plan
405's own F5 fix makes a sealed worktree sparse-exclude exactly that path (`!/.pi/extensions/`), so the F10 proof skipped
in every place workers and reviewers run — it printed `1..0 # skip` and exited 0 where it should have failed. A proof
that skips where the work happens proves nothing.

## The fix

When the file is absent, the test extracts it from the tree's own HEAD
(`git -C "$ROOT" show 'HEAD:.pi/extensions/ymir-well.ts'`) into its temporary directory and tests that copy. The
extension has no imports, so the copy is the whole unit. It skips only when `$ROOT` is not a git tree that carries the
file. The temporary directory and its EXIT trap now come before that check, so the copy has somewhere to live.

## Proof

Inside the sealed worktree (`.pi/extensions/` is not checked out here):

```
bash .agents/tests/ymir-well-observe-timeout.test.sh
```

Before: `1..0 # skip … is not checked out in this tree`. After: `ALL PASS` (5/5 — the slow write that landed, the
timeout that did not, and the prompt write).

## CHANGE LOG

- **2026-12-10** — written by the rework errand `rework-1023-81f3482` on PR #1023, at Forseti's rework item 3. Source:
  the review `state/eindri-reports/pr-zerwiz--ymir-1023-review.md`.
