# The smith `gh` recursion test hides the system `gh`

**Date:** 2026-12-04 · **Component:** forge · **Law:** `RULES/08-delivery-gate.md`

## What was wrong

The "no real gh on PATH" row in `bin/forge/tests/test_smith_gh_recursion.sh` ran the shim with
`PATH=<shim>:/usr/bin:/bin`. On a host with `/usr/bin/gh`, the shim found that real `gh` and passed
the call through (`unknown command "view"`). Two rows failed (6 passed, 2 failed), and the test
said nothing about the guard.

## What changed

That row now builds a mirror of `/usr/bin` and `/bin` that has every tool except `gh`, and runs
with `PATH=<shim>:<mirror>`. The shim is then the only `gh` on PATH, so the row tests the guard on
any host. The shim itself did not change.

## Proof

`bash bin/forge/tests/test_smith_gh_recursion.sh` now passes 8 of 8 on a host with `/usr/bin/gh`.
Before this change it passed 6 and failed 2 on that host.
