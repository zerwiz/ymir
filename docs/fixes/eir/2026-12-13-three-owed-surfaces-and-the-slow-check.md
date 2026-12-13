# Eir's three owed surfaces, and a check that looked hung

**Date:** 2026-12-13 · **Component:** eir · **Found by:** the nightly Gróa and Eir pass on a dev seat:
`could not mend: nornir claudehooks runtimepin`, with `mend:claudehooks` and `mend:runtimepin` cut at 300 s, and a
full `eir-doctor.sh check` running past 280 s.

## What was wrong

- **runtimepin** was red for the register, not the pin. `door-ward`, `home-sync-clock` and `ymir-plane-runner` named a
  Ymir tree and had no row in `config/units.yaml`. No writer can add a row, so the mend installed the pin's dependency
  closure and stayed red.
- **claudehooks** reads only the Claude rows, but ran the installer for every harness, up to three times in one mend.
- **nornir** was not hanging (about 6 s). A job whose machine is off read `DARK` from midnight until the fallback
  machine reached the job's hour, which covers the hour the nightly pass runs. It also had no mend while marked `safe`,
  so every night said "could not mend".
- **agentroad** was the slowest surface. The Hermes backend ran `hermes sessions list` once for every session.

## The fix

- The three units are registered as `adopt`: each keeps its own writer.
- `harness-extensions-install.sh --only claude` judges or syncs the Claude section alone. Eir uses it, with a 120 s bound
  (`YMIR_EIR_CLAUDE_BOUND`); no answer is red. The mend no longer syncs the other harnesses on the side.
- The runtimepin mend returns at once when an unregistered unit is the whole fault.
- The Hermes session list is read once. Eir bounds the backend listing at 90 s (`YMIR_EIR_BACKEND_BOUND`).
- nornir: an off machine whose fallback has not reached its hour is `DUE`. A seat that did not answer is remembered for
  60 s, and the local log read is bounded at 30 s. The surface's risk is `never`: it is named as owed, not mended.
- A healthy agentroad, claudehooks, nornir or runtimepin row is not read a second time for its words. The gate pack
  reads GitHub once for both the verdict and the words.

## Timings

One timed pass, run niced on a loaded box (load 45 to 90), in seconds. "Before" is the verdict plus the row's words.

| Surface | Before | After |
|---|---|---|
| claudehooks | 294 | 8 |
| agentroad | 312 | 19 |
| apps | 75 | 22 |
| gatepack | 34 to 93 | one reading (19 alone) |
| browser | 30 | 25 |
| armpin | 20 | 7 |
| nornir | 18 | 7 |
| graphics | 15 | not in the top twelve |
| runtimepin | 7 (red) · 75 (first green pass) | 2 per reading, alone |
| whole check | over 800 (sum of the surfaces) | 152 |

The times follow the load. `apps`, `browser` and `graphics` are unchanged and are still read twice.

## Test

`bin/agents/tests/test_eir_bounds.sh` (gate `eir-bounds`), one new case in `bin/seat/tests/test_backend_door.sh` and
three in `bin/engine/tests/test_units.sh`.
