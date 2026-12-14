## runtime · unversioned · 2026-12-14 — the drain presents before it consumes (plan 425)

### Why

`bin/time/saga-wake-drain.sh` had two verbs: `drain` presented, `ack` dropped. The ack consumed what was
**presented**, not what was **read**. A drain whose output was cut (by `| cut -c1-120`, by `| head -40` in two
callers, by the session start's own `cut -c1-240`, or by collapsing reports into one counted row) was followed by an
ack that dropped every line of it. On one seat a question from another arm was dropped this way: the queue said
"0 pending" and the question was gone.

Two more faults were found while proving the guard red against the old code:

- **The ack deleted the queue file.** The consume moved the queue aside and wrote back only what stayed, so an ack that
  consumed everything left no file at all. The drain then read the missing file as "0 pending". On one seat the queue
  was absent for a week while the drain said "0 pending".
- **The ledger was written only by the session start.** An ack from a turn wrote nothing, so the ledger stopped at
  2026-12-06 and an acked wake could not be recovered.

### What changed

- **A wake has an id**: `w` + the first 10 hex of the sha1 of its queue line. Every printed wake carries it.
- **No truncation that marks.** A wake up to `SAGA_DRAIN_WHOLE_MAX` (400) characters is printed whole with `[id <id>]`.
  A longer one is printed as its first part, plus `[+n chars, not marked read · whole: saga-wake-drain.sh drain --id <id>]`.
  A collapsed report row lists its wake ids and is not marked. `SAGA_DRAIN_LIMIT` holds wakes past a count: they are
  not printed and not marked. The two callers that piped the drain through `head -40` (`.claude/hooks/ymir-arm.sh`,
  `bin/voice/hermes-arm-wake.sh`) now set `SAGA_DRAIN_LIMIT=25`.
- **The record is what was printed whole.** `.wake-drained` now holds only those lines, so `ack` and `ack --all-read`
  cannot drop a wake that was cut, collapsed or held.
- **`ack <id> …`** drops only ids the last drain (or a `drain --id`) printed whole. One unknown id refuses the whole
  call (exit 4) and names it.
- **`ack <id> --force`** drops an id that was never printed whole, and writes one Runes line (`wake.ack.force`) that
  names the caller.
- **The ledger is the recovery road.** Every line an ack removes is first written whole to `<state>/wake-ledger.log` as
  `ACKED <utc>\t<id>\t<line>`. A resolved wake the drain drops is written there as `DROPPED`. Both are written before
  the moved queue is unlinked. `drain --id <id>` prints a wake whole from the queue, or from the ledger once it was acked.
- **A missing queue is reported**: `wake queue: MISSING — <path> does not exist; a missing queue is not an empty one`.
  The ack now leaves the queue file in place, empty, so a missing queue is a real fault.
- **`start`** prints what it shows uncut, and acks only the wakes it showed whole. The rest stay queued for the
  holder's next drain.

### The guard

`bin/gates/checks/wake-drain-check.sh` runs the drain against a throwaway state dir. It goes red when any of these happen:

- (a) after one whole and one long wake, a drain and `ack --all-read`, the long wake is gone.
- (b) an acked wake cannot be re-printed by `drain --id`, or the ledger has no whole copy of it.
- (c) a missing queue is read as "0 pending", or an ack removes the queue file.
- (d) `start` shows 8 of 31 wakes, and a bare `ack` or `ack --all-read` after it drops one it did not show. `start`
  runs `drain --full`, which records every wake it prints; `start` now cuts that record down to the ids it showed
  before it acks, and drops the fire-and-forget record it never showed (the judge on #1172 measured 31 queued,
  8 shown, a bare ack leaving 0).
- Plan 425 tests 2, 4 and 5 fail: an unknown id is refused, `--force` writes one Runes line, and 50 mixed wakes lose
  none unseen.

Against main's drain (`WAKE_DRAIN=<a copy beside bin/time/sol-lib.sh>`), the check prints 12 cases and 11 fail;
only "(a) the wake shown whole was acked" holds. Against this one, all 12 pass.
`bin/time/tests/test_wake_seq.sh` and `bin/time/tests/test_ack_holder.sh` still pass.

Source: plan 425 (the home's ymir ledger); register row P-0025.
