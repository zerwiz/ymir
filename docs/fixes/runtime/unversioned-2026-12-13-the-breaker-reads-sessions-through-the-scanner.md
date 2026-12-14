## runtime · unversioned · 2026-12-13 — the breaker reads sessions through the scanner

### Why
The no-progress rule needs to know whether two calls had the same arguments.

### What changed
The scanner's driver yields a hash of each call's arguments and the response's usage. Part of plan 304 phase 4.

### Files
- `src/ymir_runtime/breaker.py`
- `tools/session-scan/read.mjs`

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: written for plan 304 phase 4.
