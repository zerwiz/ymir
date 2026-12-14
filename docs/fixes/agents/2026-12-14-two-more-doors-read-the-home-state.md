# Two more doors read the home's state, not the release's

**Component:** runtime · **Date:** 2026-12-14 · **By:** the counsellor seat (the arm holder), the same class as #1170

## What was wrong

`bin/agents/erindi-brief.sh` and `bin/records/vor-crew-state.sh` took `STATE` from `$BROKK_HOME/state`. Run from the
release pin, that is `<release>/state`, while the spawner writes an errand's `<id>.meta` and `<id>.status` into the
operator's home. `vor-crew-state.sh` therefore answered "unknown" for a live errand. `erindi-brief.sh` read the spawn's
`.meta` from one shelf and checked completion on another. This is the class #1170 fixed in four other doors; these
two were left out of it.

## What changed

Both doors resolve the state shelf through `bin/vault/hoard-lib.sh` (`hoard_state_dir`) and fall back to
`$BROKK_HOME/state` only when the home cannot be resolved. `BROKK_STATE_OVERRIDE` still wins.

## Proof

`bash -n` is clean on both. Run from the pin, `bin/records/vor-crew-state.sh` now reads the errand records in the home's
`state/`.

## CHANGE LOG

- **2026-12-14** — written by the counsellor seat (the arm holder).
