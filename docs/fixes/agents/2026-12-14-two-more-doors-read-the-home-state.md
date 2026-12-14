# Two more doors read the home's state, not the release's

**Component:** agents · **Date:** 2026-12-14 · **By:** the counsellor seat (the arm holder), the same class as #1170

## What was wrong

`bin/agents/erindi-brief.sh` and `bin/records/vor-crew-state.sh` took `STATE` from `$BROKK_HOME/state`. Run from the
release pin, that is `<release>/state`, while the spawner writes an errand's `<id>.meta` and `<id>.status` into the
operator's home. `vor-crew-state.sh` therefore answered "unknown" for a live errand. `erindi-brief.sh` read the spawn's
`.meta` from one shelf and checked completion on another. This is the class #1170 fixed in four other doors; these
two were left out of it.

## What changed

Both doors resolve the state shelf through `bin/vault/hoard-lib.sh` (`hoard_state_dir`) and fall back to
`$BROKK_HOME/state` only when the home cannot be resolved. `BROKK_STATE_OVERRIDE` still wins.
`erindi-brief.sh` sources the resolver once, before it resolves anything, so `BROKK_DATA_OVERRIDE` no longer changes
which state shelf it reads; its status shelf is the same `STATE`.

## Proof

`bin/records/tests/test_home_state_doors.sh` runs both doors against a temporary home and a separate code tree. It
passes on this change: the home is read without `BROKK_STATE_OVERRIDE`, `erindi-brief.sh --relaunch` finds the record
with only `BROKK_DATA_OVERRIDE` set, and the override still wins.

The same test with main's two scripts in place:

```control
not ok - vor-crew-state reads the home's record (got: state: unknown · source: none · no metadata for t1)
not ok - erindi-brief --relaunch finds the home's record with only BROKK_DATA_OVERRIDE (got: error: --relaunch requires an existing task record at <code tree>/state/t1.meta)
not ok - its status file is on the home's shelf (got: )
ok - BROKK_STATE_OVERRIDE wins in vor-crew-state
ok - BROKK_STATE_OVERRIDE wins in erindi-brief
test_home_state_doors.sh: FAILED
```

## CHANGE LOG

- **2026-12-14** — written by the counsellor seat (the arm holder) under `docs/fixes/runtime/`.
- **2026-12-14** — a worker, on the judge's items for #1178: moved to `docs/fixes/agents/`, the single sourcing of the
  resolver added to "What changed", and the Proof now names the test and shows main's result.
