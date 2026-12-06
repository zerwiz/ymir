# The errand test declares its kill

**Date:** 2026-12-06 · **Component:** seat · **Found by:** the nightly NSR compliance job (`check_platform`, 2026-12-05)

## What broke

`bin/seat/tests/test_errand_procs.sh` line 15 cleans up with `kill -9` and gave no reason, so
`.compliance/gates/check_platform.sh` failed and the nightly compliance job reported 4 of 5 gates.

## The fix

The line carries the `# kill:` declaration the gate asks for: the fake errands sleep forever, and the test must
not leave them behind. The gate passes; the test's own checks still pass.
