# A toast's waiter lets go after an hour

**Date:** 2026-12-12 · **Component:** notify · **Found by:** plan 409 §5 (the lean house), reading the heart's processes

## What broke

A toast that opens something when clicked starts a waiter (`open-target.sh __wait`), which listens for the click in
its own scope. The notify-send road listened until the toast closed, with no limit; the D-Bus road for 24 hours. On a
seat with no desk in front of it, nothing ever closes a toast. The heart (sessions with no seat) held **27 waiters,
106 MB, the oldest 7 hours old**, and every notice added one: a list that only grows.

## The fix

Every waiter lets go after `YMIR_NOTIFY_WAIT_S` seconds (default 3600), on both roads: `timeout` around
`notify-send --wait`, and the D-Bus road's own clock. A click inside the hour opens as before; letting go opens nothing.

## Test

`bin/notify/tests/test_open_target.sh`: a notify-send that never answers is let go after the wait, and opens nothing;
a click inside the wait still opens; the D-Bus road reads the same wait. The old code fails the first and the last.

## After merge

Waiters already running on the heart keep waiting until their toast closes or the box restarts; none is killed by
this change. New notices take the pin's code at once.
