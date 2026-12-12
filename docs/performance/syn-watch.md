# Performance: the standing arm (`src/ymir_runtime/watch.py`, unit `ymir-syn-watch`)

Measured 2026-12-12 on the heart, read-only, and on this seat.

| | Before | After |
|---|---|---|
| CPU, the heart, 24 h | 6.8 % of a core | |
| CPU, the heart, 30 s sample | 1,912 ms (6.4 %) | |
| The lock read, per 5 s cycle (the heart) | 0.31–0.34 s user CPU (bash and a fresh interpreter) | 0.17 ms, in process |
| Memory, the heart | 20 MB (peak 44 MB) | unchanged |

The lock read was nearly all of the unit's CPU. The arm now calls `ymir_runtime.state.lock.lock_owner` itself, the
same function the shell library runs as a child.

Budget: `{ memory_mb: 64, idle_cpu_pct: 2 }`. Test: `src/ymir_runtime/tests/test_watch.py` (`SessionOwnerTest`), run by
the gate `9198-syn-watch-lean`. The rest of a cycle (the hand-off sweep, a shell door) was left as it is: its slow
part already runs once a minute.

## CHANGE LOG

- **2026-12-12** — measured and written by the lean-house round (plan 409 §5).
