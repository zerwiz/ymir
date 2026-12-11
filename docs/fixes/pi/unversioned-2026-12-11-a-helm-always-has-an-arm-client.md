# A helm always has an arm client

**Date:** 2026-12-11 · **Component:** pi · **Found by:** the features council, ruling of 2026-12-11

## What broke

A wake in the helm's queue did not reach its pi turn. The arm had raised it into its delivery slot, and no client was
waiting: the client was started only by a `gna_watch_arm` call, and after five failed retries it was never started again.
The slot held the same line for a day.

## The fix

`gna-pi-watch.ts` checks every 5 seconds. A session that owns the lock gets a client. A session that armed before, or sits
in the helm's herdr pane, gets one back once the lock is vacant or held by the `lock-hold.sh` stand-in. A live session's
lock is never taken by this check.

## The test

`.agents/tests/pi-watch-keeper.test.mjs` drives the real extension: armed with no tool call, a raised wake reaches the
session, a live holder keeps its lock, and the helm arms again over the stand-in.

## CHANGE LOG

- 2026-12-11 — written with the fix.
