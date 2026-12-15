# A copied door finds loud-stop through the pin

**Date:** 2026-12-15 · **Component:** snotra · **Plan:** 435 (P-0156, P-0195)

## What broke

`fleet-ensure.sh` copies the ear's doors into `~/.fleet`. Plan 389 made each door source `bin/gates/loud-stop.sh`
by walking four folders up; from the flat copy that walk reached `/`, and `snotra-detect.service` died at start
with `//bin/gates/loud-stop.sh: No such file or directory`.

## The fix

The doors already look beside themselves, then in `SNOTRA_DOORS_DIR`, then in `YMIR_ROOT_DIR` or
`~/ymir-runtime`. The pin fallback is now proved: a copy with no environment at all finds loud-stop through the
pin under the operator's home.

## Test

`systems/snotra/tests/test_copied_doors_find_loud_stop.sh` adds the no-env case; the gate `snotra-flat-copy` runs
it. 12 checks pass.

## CHANGE LOG

- 2026-12-15 — written with the fix.
