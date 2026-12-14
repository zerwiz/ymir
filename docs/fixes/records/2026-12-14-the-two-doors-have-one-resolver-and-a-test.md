# The two doors have one resolver and a test

**Component:** records · **Date:** 2026-12-14 · **By:** a worker, on the judge's items for #1178

## What was wrong

`bin/agents/erindi-brief.sh` sourced `bin/vault/hoard-lib.sh` only when `BROKK_DATA_OVERRIDE` was unset, and asked it
for the state shelf before the second sourcing. With that override set, `STATE` was the code tree's `state/` while the
status shelf was the home's. No test held either door to the home's state.

## What changed

The resolver is sourced once, first, and `STATE` and the status shelf are the same value.
`bin/records/tests/test_home_state_doors.sh` covers this and `bin/records/vor-crew-state.sh`.

## Proof

`bin/records/tests/test_home_state_doors.sh` passes; its result against main's two scripts is in
`docs/fixes/agents/2026-12-14-two-more-doors-read-the-home-state.md`.

## CHANGE LOG

- **2026-12-14** — written by a worker, rework of #1178.
