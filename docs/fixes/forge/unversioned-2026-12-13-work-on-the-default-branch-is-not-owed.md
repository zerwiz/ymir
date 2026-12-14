# Work already on the default branch is not owed

**Date:** 2026-12-13 · **Component:** forge (`bin/forge/landing_owed.py`)

## What was wrong

`veil.sh owed` kept two reports open that owed nothing.

- A worker pushed straight to its repository's `main` (a content repository). The detector asked for a pull
  request. None can be opened for commits the base already holds, so the item could never close.
- A report said `commit: nothing committed (…)`. The detector knew only the word `none`, read this as a commit, and
  called it `unpushed`.

## The fix

- `nothing committed` counts as no commit, like `none`.
- A record whose branch is origin's default branch, and whose commit that branch already holds, is landed. The check
  reads local git only. A commit origin does not hold is still owed, and so is a refused push.

## Proof

`bash bin/forge/tests/test_landing_owed.sh`: three new cases (empty words, unheld commit, held commit).

## CHANGE LOG

- 2026-12-13 — Eindri `sindri-land-or-retire-heimdall-479fc815`: written with the fix (plan 410 A1).
