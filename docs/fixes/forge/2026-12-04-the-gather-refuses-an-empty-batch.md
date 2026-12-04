# The gather refuses a batch that changes nothing

**Date:** 2026-12-04 · **Component:** forge (`bin/forge/gather.sh`)

## What was wrong

PR #995 gathered one errand, `revert-hlidskjalf-surfaces`, that had already shipped on main through
#969 as a squash. A squash leaves the errand's branch outside main's ancestry, so `finished_ids` and
the ancestor check in `merge_target` (`git merge-base --is-ancestor`) still picked it. The batch
merged to main's own tree, passed the gates, and opened a pull request with no change in it. The
judge asked for it to be closed and for the gather to refuse such a batch.

## The change

- `bin/forge/gather.sh` gains `refuse_empty`: when the gathered head's tree equals
  `$REMOTE/$BASE` (`git diff --quiet`), it stops with exit 4 and says the batch changes nothing.
  It runs before the gates (no gate time spent on an empty batch) and again before the push (main
  may absorb the same change while the gates run). The refused worktree is left for the helm, and
  the help line names it.
- A batch that mixes a shipped errand with a live one still gathers: only an empty batch is refused.
- The `Exit:` line of the header names code 4.

## Proof

`bin/gates/tests/test_gather_refuses_empty.sh` (gate `0161-gather-refuses-empty`), 6 passed:
an empty batch exits 4, says why, runs no gate and names its worktree; a batch with one live
errand still gathers and is gated. With both `refuse_empty` calls disabled it fails 5 of 6.

## CHANGE LOG

- 2026-12-04 — written (the judge's item 2 on #995).
