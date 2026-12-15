# Merge tier skips generated registers and reads a deletion by status (P-0177, P-0180)

**Date:** 2026-12-15 · **Component:** forge · **Plan:** 443

## What broke

`bin/forge/merge-tier.py` held a pull request at T2 (the operator's seal) whenever its only gate-path change
was the generated `bin/gates/INDEX.md` that every catch-up merge rewrites (P-0177). It also read a file with
zero additions and some deletions as a DELETED file, so a pull request that only removed lines from a file
that stayed was held as "deletes `<file>`" (P-0180).

## What changed

- `tier()` filters generated paths out before any T2/tier rule; a generated-only pull request is T0 (built
  registers never decide a gate tier).
- The GitHub path reads the file's own `status`/`changeType` (`removed`/`DELETED`) for deletions; additions and
  deletions counts never decide a deletion. A modified file with `0` additions is ordinary code.
- `tests/test_work_road.py`'s existing tier checks still pass; the new gate runs the fuller proof.

## Test

`bin/forge/tests/test_merge_tier.py` — new, deleted, deletions-only line removal, generated-only, mixed docs +
generated, and a fake `gh` proving `changeType: MODIFIED` with 0 additions is T1 while `DELETED`/`removed` is T2.
Gate: `bin/gates/checks.d/0516-merge-tier.sh`.

## Files

- `bin/forge/merge-tier.py`
- `bin/forge/tests/test_merge_tier.py`
- `bin/gates/checks.d/0516-merge-tier.sh`

## CHANGE LOG

- **2026-12-15** — written with the change (plan 443): generated paths skipped by the tier classifier and
  deletions classified by file status. Source: plan 443.
