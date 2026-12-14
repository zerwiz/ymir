# The installed Rödd window is not a call

**Date:** 2026-12-14 · **Component:** desk · **Found by:** the fleet-update loop

## What broke

`bin/desk/in-call.sh holder` printed `ymir-rodd` on a dev seat for hours, with no call. The installed Rödd window
(electron) names its capture stream by its desktop app id, `ymir-rodd` (`bin/desktop/app-lib.sh`). The guard's ignore
list named Rödd only as `rodd` and `@zerwiz/rodd`, so an open Rödd window read as "the operator is in a call". Every
restart and every update that re-seats the desktop was held on that seat while the window stayed open.

## The fix

The default ignore list in `bin/desk/in-call.sh` also names `ymir-rodd` and `ymir-bilskirnir`, the app ids of the two
house voice windows. The match stays anchored, so another app whose name only starts with them is still a call.

## The test

`bin/desk/tests/test_in_call.sh`: two new checks (the `ymir-rodd` stream is not a call; `ymir-roddish-meet` still is).
9 passed, 0 failed.

## CHANGE LOG

- 2026-12-14 — written with the fix.
