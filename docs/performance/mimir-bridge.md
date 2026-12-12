# Performance: the well bridge (`bin/bridge/mimir-bridge.py`, unit `mimir`)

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

- **2026-12-12** — measured and written by the lean-house round (plan 409 §5).
