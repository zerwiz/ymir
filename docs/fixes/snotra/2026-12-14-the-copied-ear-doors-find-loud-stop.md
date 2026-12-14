# The copied ear doors find loud-stop

**Date:** 2026-12-14 · **Component:** snotra · **Found by:** the fleet-update loop

## What broke

`snotra-detect.service` failed on a dev seat with `//bin/gates/loud-stop.sh: No such file or directory`, and hit its
start limit. Plan 389 made `snotra-detect.sh`, `snotra-capture.sh` and `snotra-live.sh` source `bin/gates/loud-stop.sh`
by walking four folders up from their own path. `bin/fleet/fleet-ensure.sh` copies these doors into `~/.fleet`, and the
units run the copy, so the walk reached `/` and every start died at line 10. The ear's call watch has been down on such
seats since the plan landed (2026-12-04).

## The fix

Each of the three doors looks for loud-stop by its own path first, then in the doors dir its unit names
(`SNOTRA_DOORS_DIR`), then in `YMIR_ROOT_DIR` or `~/ymir-runtime`. It sources loud-stop only when it is found, so a
missing helper never stops the door.

## The test

`systems/snotra/tests/test_copied_doors_find_loud_stop.sh` copies each door into a scratch `.fleet` and runs its head:
9 passed, 0 failed. Against the old doors it fails (no lookup).

## CHANGE LOG

- 2026-12-14 — written with the fix.
