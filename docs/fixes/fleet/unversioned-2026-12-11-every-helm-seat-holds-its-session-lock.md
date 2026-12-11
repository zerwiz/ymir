# Every helm seat holds its session lock

**Date:** 2026-12-11 · **Component:** fleet · **Found by:** the features council, ruling of 2026-12-11

## What broke

On a dev seat the session lock file vanished: Nornir retired with `no live session lock` and the canary's arm probe read
`session=none`. Only the heart had a lock holder, written by hand.

## The fix

`ymir-seat-lock` is in the unit register for heart, forge and dev seats, and `fleet-ensure.sh ensure` writes and starts it.
A transient unit of the same name is stopped first, because it shadows the written file.

## The test

`bin/fleet/tests/test_seat_lock_unit.py`: the real writer renders it from the pin, a hand gets none, a transient unit is
stopped before the written one starts.

## CHANGE LOG

- 2026-12-11 — written with the fix.
