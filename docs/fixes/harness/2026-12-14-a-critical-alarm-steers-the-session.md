# 2026-12-14 — a CRITICAL alarm no longer waits for the whole turn (plan 344)

The wake watcher steered a session only for a person's line or an errand's question. A `CRITICAL` notice is classed
`report`, so it was queued as a follow-up and waited behind every tool call of the running turn.

`saga-wake-drain.sh classes` now adds `critical=N` when a CRITICAL notice waits, and `gna-pi-watch.ts` delivers that
wake as a `steer`, after the current tool calls. The class stays `report`. A report that only mentions the word is not
counted. Plan 344 phase 2 (a new alarm is never a repeat) already held, because the repeat floor compares the queue's
content; a test now proves it.

Tests: `.agents/tests/saga-wake-drain-classes.test.sh`, `.agents/tests/pi-watch-keeper.test.mjs`.

## CHANGE LOG

- 2026-12-14 — written with the change.
