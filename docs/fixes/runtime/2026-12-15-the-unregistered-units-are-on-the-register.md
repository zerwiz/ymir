# The unregistered units are on the register

**Date:** 2026-12-15 · **Component:** runtime · **Plan:** 435 (P-0151)

## What broke

`gimle-oidc`, `whiteboard-proof` and `ymir-update-loop` were installed by their own writers and named on no row of
`config/units.yaml`. `units.sh check` reported a stray that no writer could mend, because a writer cannot register a
unit.

## The fix

The three join the adopted rows of the register (`rodd-voice` and `rodd-toolbox` were already there). `write` moves
an adopted unit onto the pin; `check` now judges it as registered. Nothing is rendered from the tree, because the
tree ships none of them.

## Test

`bin/engine/tests/test_units_registered_named.sh` (gate `units-registered`) keeps the five named rows in the
register. `test_units.sh` still passes 68 checks.

## CHANGE LOG

- 2026-12-15 — written with the fix.
