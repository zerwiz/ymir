# Only the helm keeps an arm client

**Date:** 2026-12-11 · **Component:** pi · **Found by:** the features council, ruling of 2026-12-11, and the judge of
PR #1046 at head `6ce8127df`

## What broke

The keeper (`keepArmed` in `.pi/extensions/gna-pi-watch.ts`) armed every pi session whose lock read `owned`. A seat-home
Eindri worker owns its own seat lock — session start seats it — so **every pi worker got an arm client of its own**, and
sometimes a detached watch daemon beside the helm's. A worker is not the helm: the arm delivers the helm's wakes, and a
worker's second client competed for the same delivery slot.

## The fix

Arming on `owned` now needs a claim to the helm: the helm flag, the helm's remembered herdr pane (`state/.pi-helm-pane`),
or **the machine's own primary lock** (`<machine state dir>/brokk.lock`, never a seat home's per-home lock). A seat home
is read from `BROKK_STATE_OVERRIDE` / `BROKK_HOME_KIND=eindri`, the same two markers the lock resolver already uses. A
deliberate `gna_watch_arm` is still honoured — that is a hand asking, not a keeper guessing.

`docs/fixes/pi/unversioned-2026-12-11-a-helm-always-has-an-arm-client.md` is the note this one corrects; its body was
corrected in place at the same time, because a note that describes code it no longer matches is a record that lies.

## The test

`.agents/tests/pi-watch-keeper.test.mjs` gained **a worker session that owns its seat lock starts no arm client** (it
fails on the old code and passes now), and still proves the helm half: the session that owns the machine's primary lock
arms with no tool call, a raised wake reaches the session, a live holder keeps its lock, and the helm arms again over
`bin/seat/lock-hold.sh`.

Run: `bun .agents/tests/pi-watch-keeper.test.mjs`

## CHANGE LOG

- 2026-12-11 — written with the fix (rework-1046-6ce8127, PR #1046).
