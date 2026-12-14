# A unit that is turned off or retired leaves nothing failed behind

**Date:** 2026-12-14 · **Component:** engine (`bin/engine/units.py`, `config/units.yaml`,
`bin/engine/tests/test_units_off.sh`)

## What was wrong

- A door this machine does not name was disabled, but its unit stayed `failed` from its last run. Its file also kept
  old settings (no `SuccessExitStatus=78`) and an old tree.
- `gimle-project` ran a script that left this tree with the board engine (plan 335). It failed with exit 127.
- `review-seat` names the judge's own clone on purpose, and `check` read that clone as a unit off the pin.
- `home-door` and `ymir-voice-gate` were not in the register, so the `runtimepin` surface was owed every night.

## What changed

- A unit that is turned off has its kept file re-rendered and its failed state cleared (`reset-failed`). Nothing is
  enabled or started.
- A new entry mode, `retired`, turns off what an old install left and keeps the file. `gimle-project` is retired.
- `own_tree: CLONE` lets `check` accept the clone that `review-seat` names.
- `home-door` and `ymir-voice-gate` are registered as `adopt`.

## Proof

`bash bin/engine/tests/test_units_off.sh`: 8 passed. `test_units.sh`: 66 passed. `test_units_drift.sh`: 9 passed.
