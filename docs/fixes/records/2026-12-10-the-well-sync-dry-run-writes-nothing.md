# The well sync's dry run writes nothing

**Date:** 2026-12-10 · **Component:** records (plan 405, F6)

## What was wrong

`bin/time/well-vault-sync.sh --dry-run` still ran export, union and reseed against the real log, and staged it. Only
the commit was skipped, so the next real run (the scheduled `--mode sync`) committed what the dry run had staged. An
unknown flag such as `--dry` was silently ignored, so the real sync ran.

## The fix

With `--dry-run` the door touches nothing: no log tool, no fetch, no staging, no commit, no push. It compares the
log on disk with the origin ref the home already holds and says what a pull would take and a push would publish,
naming how old that ref is. An unknown flag is refused with exit 2.

## Proof

`bin/time/tests/test_well_sync_dry_run.sh`. `bin/time/tests/test_well_sync_own_path.sh` still passes., made to fail first.

## CHANGE LOG

- **2026-12-10** — written by an Eindri smith on the plan 405 errand, for the Allfather. Source: plan 405.
