## engine · 2026-12-12 — the heart proves the code, not its home, and the gate's two stale reds are mended

### Why

The heart's update loop held main at `23be44155daa` (exit 4, `ymir-update-loop.service` failed) while GitHub's gate had
proven the same sha green. Its proof log named five red gates. Each was read on the heart and run again on a second seat at
the same sha:

| Gate | On CI | On a seat | Cause |
|---|---|---|---|
| `everything-up` | skip | FAIL | the test called the MCP face's `todo` door, which plan 348 removed (#923); CI has no mcp SDK, so it never ran there |
| `wake-seq` | pass | FAIL 1 of 600 | a real race: a writer that opened the queue just before the ack moved it aside wrote into the moved file after it was read, and the ack unlinked it |
| `queue` | skip | FAIL | the home's `queue.md` is stale — home data, not code |
| `plan-ledger` | skip | FAIL | 119 new plan-contract gaps in the home's plans 411–416 — home data, not code |
| `portability` | skip | FAIL | the ratchet's baseline lives in the home, written 2026-11-02; the code has risen since, unseen by CI |

A red proof is recorded once per sha, so no later fix in the home could release that sha: the heart had to wait for the
next merge, which would meet the same home.

### What changed

- `bin/engine/update-loop.sh`: the proof runs `ci-verify.sh` with an empty `YMIR_HOME` of its own, as CI runs it. The
  home's own wards still run on the clock; they no longer decide whether the heart takes code.
- `bin/time/saga-wake-drain.sh` `consume_lines`: the move settles 50 ms before the read, and whatever the moved file grew
  by after the read is given back to the queue before the file is removed.
- `bin/seat/tests/test_everything_up.sh`: proves the face carries no `todo` door (plan 348) and that clearing through the
  one writer, from the tail, leaves nothing — instead of calling the removed door.

### Proof

- `bin/engine/tests/test_update_loop_proof.sh`: 17 passed; the new row fails on the old loop.
- `bin/time/tests/test_wake_seq.sh`: the old drain lost 1 of 600 in 1 of 6 parallel runs; the new one lost none in 12.
- `bin/seat/tests/test_everything_up.sh`: 30 passed, 0 failed (was 28 and 2).

### Still owed (the home's, not this change's)

The portability count rose (`stat -c` 49→64, `flock` 9→26 and four more): that is real drift in the code, and the ratchet
could not see it on CI because its baseline is private. The queue view and plans 411–416 want their keepers.
