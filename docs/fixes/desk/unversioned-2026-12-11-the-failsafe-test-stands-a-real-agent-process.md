# The desk failsafe test stands a real agent process

**Date:** 2026-12-11 · **Component:** desk · **Found by:** the features council, ruling of 2026-12-11

## What broke

Nine `F2` checks in `bin/seat/tests/test_desk_failsafes.sh` failed. The stand-in agent was a copy of `sleep` named `pi`.
Where coreutils is one multicall binary, a copy under that name runs no applet and exits at once.

## The fix

The stand-in is a copy of `bash` named `pi`, waiting on a fifo with a builtin. The failsafe's own code was right.

## The test

The test itself: 44 passed, 0 failed, twice in a row.

## CHANGE LOG

- 2026-12-11 — written with the fix.
