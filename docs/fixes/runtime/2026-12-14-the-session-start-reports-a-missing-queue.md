## runtime · unversioned · 2026-12-14 — the session start reports a missing queue; the drain's tests hold plan 425

### Why

This follows `2026-12-14-the-drain-presents-before-it-consumes.md`, in the same pull request.

- **The session start still called a missing queue "0 pending".** The drain itself already reported a missing queue,
  but `saga-wake-drain.sh start` printed "nothing was owed — 0 pending" whenever no wake was printed.
- **Two existing tests asserted the defect plan 425 removes.**
  - `.agents/tests/saga-wake-drain-start.test.sh` expected the start to ack all 31 queued wakes after showing 8.
  - `.agents/tests/saga-wake-drain-classes.test.sh` expected an ack to consume reports that were only collapsed into
    one counted row.

### What changed

- `start` passes the drain's `wake queue: MISSING` line on, and never says "0 pending" for a missing queue.
- The start test now expects these:
  - 8 wakes shown whole, each with its id
  - 8 acked and 23 still queued
  - every acked wake in the ledger as `ACKED`
  - the ledger only ever grows
  - a second start takes the next 8
  - a missing queue named as missing
- The classes test now expects `ack --all-read` to drop only the 4 wakes shown whole. The 19 collapsed reports stay
  queued until `drain --full` opens them. The multiset diff is still proved.

Source: plan 425.
