# The standing arm reads the helm lock in its own process

- **When:** 2026-12-12
- **Component:** engine (`src/ymir_runtime/watch.py`, unit `ymir-syn-watch`)
- **Source:** plan 409 §5, the lean-house round

## Symptom

`ymir-syn-watch` used 6.8 % of a core on the heart over 24 h, while idle, with no session seated.

## Cause

Every 5 s cycle, `session_owner` asked the Gleipnir library for the lock owner by running `bash -c`. The library runs
`ymir-state.sh lock owner`, which starts a fresh Python interpreter. On the heart that cost 0.31–0.34 s of CPU per
cycle. The unit averaged 0.32 s per cycle (1,912 ms in a 30 s sample), so the lock read was nearly all of it.

## Fix

The arm calls `ymir_runtime.state.lock.lock_owner` in its own process. It is the same function the library's child
runs, so the answer is the same (a test checks it against the library). An unreadable lock still reads as no owner.
The lock read now costs 0.17 ms of CPU.

`ymir-syn-watch` gets a budget line in `.agents/config/units.yaml`: `{ memory_mb: 64, idle_cpu_pct: 2 }`.

## Tests

- `src/ymir_runtime/tests/test_watch.py`, `SessionOwnerTest`: the lock is read with no child process, and the in-process
  answer matches `gleipnir_lock_owner`. The code on main fails the first.
- Gate `bin/gates/checks.d/9198-syn-watch-lean.sh`.

## To take effect

Restart `ymir-syn-watch.service` on each seat after its pin moves.
