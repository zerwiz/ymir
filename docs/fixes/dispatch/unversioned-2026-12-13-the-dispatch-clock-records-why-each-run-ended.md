## dispatch · unversioned · 2026-12-13 — the dispatch clock records why each run ended

### Why
A run left no terminal reason in the shared record.

### What changed
Each run ends `success`, `no-op` or `blocked` in the breaker record. Part of plan 304 phase 4.

### Files
- `bin/dispatch/dispatch.py`

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: written for plan 304 phase 4.
