# The landing clock reads git when no record speaks

**Date:** 2026-12-12 · **Component:** time · **Found by:** build queue row 1.12 (plan 410 A3)

## What broke

The daily landing clock named an errand only when its report held a `## Record` block. A worker that never ran the
terminal act leaves no such block, so its branch of finished commits raised no wake at all. Also:

- a `failed` errand with commits was not counted;
- an errand with no report was never looked at;
- a judge (`kind=scout`) was named for the head it judged;
- a branch quoted in a hand-written record was carried with its backticks;
- a record with no repo, or naming a removed worktree, could not be asked about on GitHub;
- errands already landed were asked again every day, and used up the 40 questions before a newer stranded one.

## The fix

`bin/forge/landing_owed.py`: with no recorded commit, the errand's own branch is read from the project its `.meta`
names (`git cherry` against the default branch). `failed` is finished. An errand with only a status file is a
candidate. A scout's record lands nothing. A landed errand is asked once, until it finishes anew. A branch read from
git is not named while GitHub does not answer. The verb is also `ymir landing`.

## The test

`bin/forge/tests/test_landing_owed.sh` section 6: a 25 h branch with no PR raises exactly one wake over two runs. The
section failed before the change. `tests/core/test_cli.py` asks `ymir landing --help`.

## CHANGE LOG

- 2026-12-12 — written with the fix (errand wave1-1-12-landing-clock).
