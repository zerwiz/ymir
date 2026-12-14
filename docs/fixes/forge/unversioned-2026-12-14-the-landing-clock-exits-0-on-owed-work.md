# The landing clock exits 0 on owed work

**Date:** 2026-12-14 · **Component:** forge · **Found by:** plan 410, Part A

## What broke

`saga-land-warnings.sh --clock` exited 3 whenever it raised its wake. The scheduler reads any non-zero exit as a failed
job, so each run that found owed work also raised a "job failed (rc=3)" alert.

## The fix

Owed work is a state, not a fault: `landing_owed.py clock` exits 0 whether or not it woke. The `owed` verb keeps exit 3.
A branch is also rung only once, even when several errands stand on it.

## The test

`bin/forge/tests/test_landing_owed.sh` section 5: the waking run exits 0, and a second errand on a named branch does not
ring again.
