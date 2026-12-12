# Performance: what each Ymir app holds and burns

Plan 409 §5 (the lean house) measures every app once, fixes its waste, and leaves a budget behind. This page keeps the
measured numbers per app, with the date. The budget lines live where the unit is declared (`config/units.yaml`, or
the app's `app.yaml`), and the box watch's memory ledger rings when an app passes its own (`docs/features/the-lean-house.md`).

How an app is measured: idle for 10 minutes, then in use, memory and CPU every minute; a leak hunt by language
(tracemalloc, heap snapshots, pprof); and the house's known wastes (polling while nobody looks, a thread per task,
re-reading a file that only grows, asking a dead road, a list that only grows, a window left open).

## The well bridge (`bin/bridge/mimir-bridge.py`, unit `mimir`)

Measured 2026-12-12, on this seat (28 cores) against a scratch copy of the well, and on the heart read-only.

| | Before | After |
|---|---|---|
| Live, this seat | 650 MB, 96 threads | |
| Live, the heart (8 cores) | 665 MB, 42 threads | |
| One agent scope in use | 266 MB, 70 threads | 265 MB, 7 threads |
| Each further agent scope | +126 MB | 0 MB |
| At rest (10 min unused) | as in use | 97 MB |
| Idle CPU | 0 % | 0 % |

Budget: `{ memory_mb: 320, idle_cpu_pct: 1 }`. Test: `bin/bridge/tests/test_mimir_bridge_lean.sh`. The one model
(bge-small, quantised ONNX) is about 170 MB of the 265; it was left as it is (see the fix note
`docs/fixes/bridge/2026-12-12-the-well-bridge-holds-one-model-and-rests.md`).

## CHANGE LOG

- **2026-12-12** — opened by the lean-house round (plan 409 §5) with the well bridge.
