# A helm always has an arm client

**Date:** 2026-12-11 · **Component:** pi · **Found by:** the features council, ruling of 2026-12-11

## What broke

A wake in the helm's queue did not reach its pi turn. The arm had raised it into its delivery slot, and no client was
waiting: the client was started only by a `gna_watch_arm` call, and after five failed retries it was never started again.
The slot held the same line for a day.

## The fix

`gna-pi-watch.ts` checks every 5 seconds. **Only the helm gets an arm client.** The helm is the session that holds the
machine's own primary lock (`…/ymir/brokk.lock`), the session that armed before, or the one sitting in the helm's herdr
pane (`state/.pi-helm-pane`). A seat home keeps a per-home lock of its own (a worker's `BROKK_STATE_OVERRIDE` state
dir), and holding that is no claim to the helm: a worker session that owns its seat lock starts nothing. A helm session
that armed before, or sits in the helm's pane, gets a client back once the lock is vacant or held by the
`lock-hold.sh` stand-in. A live session's lock is never taken. A deliberate `gna_watch_arm` is still honoured — that is
a hand asking, not a keeper guessing.

## The test

`.agents/tests/pi-watch-keeper.test.mjs` drives the real extension: a worker session that owns its seat lock starts no
arm client, the session that owns the machine's primary lock arms with no tool call, a raised wake reaches the session,
a live holder keeps its lock, and the helm arms again over the stand-in.

## CHANGE LOG

- 2026-12-11 — written with the fix.
- **2026-12-11** — the council-fix rework (PR #1046, judged at 6ce8127df): *The fix* and *The test* said "a session that
owns the lock gets a client", which the code no longer does. Was: that sentence, and a test list without the worker case.
  Why: a seat-home Eindri worker owns its seat lock, so arming on "owned" alone gave every pi worker an arm client and a
  possible detached watch daemon (features council ruling, 2026-12-11). Source: PR #1046, rework item 1.
