# The call after the identity gate rides out a timeout too

**Date:** 2026-12-13 · **Component:** forge · **Found by:** the judge of PR #1136, round 1.

## What broke

The first half of this change taught the warden doors' identity gate to skip the pass (exit 75) when GitHub does not
answer. In two doors the very next GitHub call was still raw, so the same timeout, one call later, still ended the unit
`failed`:

- `bin/forge/issue-watch.sh`: `gh issue list … || exit 1`.
- `bin/forge/review-watch.sh`: `gh auth status` (which asks the network) → `refuse` → exit 3.

## The fix

Both calls go through `github_call`. When every try fails on the network they end with `github_tempfail <door>`
(one plain line, exit 75), the same three lines `pr-watch.sh` uses. A real refusal keeps its old exit: 1 for the issue
list, 3 with the old refusal text for `gh auth status`.

## Proof

`bin/forge/tests/test_github_reach.sh` now runs the two real doors with a stand-in `gh` whose identity call answers
and whose next call never does: each door exits 75 with its line, and a refusal keeps 1 and 3. On the code before this
fix the five new timeout checks fail (40 passed, 5 failed); with it, 45 passed, 0 failed.
