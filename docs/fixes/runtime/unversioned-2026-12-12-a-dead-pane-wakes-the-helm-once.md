# runtime · unversioned · 2026-12-12 — a dead pane wakes the helm, once

Queue row 1.10 (plan 384). 99 of 105 recorded errand failures were "the pane held no agent". #1035 re-seats such a
seat once and tells the helm. It did not do so from the arm that runs as a service.

### What was wrong

- **The arm could not see any pane.** `ymir-syn-watch.service` sets a `PATH` without `~/.local/bin`, where herdr
  installs itself. Under that `PATH` every seat read `UNKNOWN — herdr is not installed`, and the re-seat and the
  errand checks judged nobody.
- **An undelivered line stopped the errand checks.** The dead-pane line left only through the arm's one delivery slot.
  While a line nobody carried out sat in it, no errand was judged.
- **One death could wake twice.** The arm named it, and the liveness sweep queued its own wake. During a re-seat the
  sweep also read "already re-seated" as a refusal and recorded the seat dead.

### What changed

- `watch.py` adds `~/.local/bin` to the `PATH` of the arm and of every door it runs. So a unit installed earlier is
  healed by the next release. The `ymir-syn-watch` and `nornir` unit templates carry it too.
- `wake_dead_panes` puts a dead worker on the durable wake queue on every heartbeat, before the handoff sweep. It marks
  the delivery ledger `dead-woke`, so the liveness sweep corrects the record and tells the well without a second wake.
- A queue write that fails is not marked. The errand's key is taken back, the handoff sweep waits, and the next
  heartbeat says it again.
- A seat is not called dead in its first 60 seconds, when it has filed its report, or while a harness process still
  stands in its worktree.
- `reseat` answers "a re-seat is under way" to a second caller while the first is still starting the seat.

### Proof

- `src/ymir_runtime/tests/test_pane_death.py` runs the real arm with a herdr stand-in in `~/.local/bin` and a full
  delivery slot. Before the change: no wake. After: exactly one, naming the errand.
- The same file covers the failed queue write, the well's episode after the arm's wake, and the three cases that are
  not yet a death (first minute, filed report, harness still in the worktree).
- `test_reseat.py` covers the second caller.

### Not changed

- Blocked, stalled and false-done lines still leave through the delivery slot, so an undelivered line still holds
  them back. That is a separate repair.

## CHANGE LOG

- 2026-12-12 — written by errand `wave1-1-10-pane-death-wake` (queue row 1.10).
- 2026-12-12 — the same errand, after the judgement of #1089: moved to `runtime/`; the well keeps its episode; a failed
  queue write is retried.
