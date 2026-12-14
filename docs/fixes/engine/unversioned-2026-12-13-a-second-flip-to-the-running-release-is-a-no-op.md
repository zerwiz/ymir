## engine · unversioned · 2026-12-13 — a second flip to the running release is a no-op

### Why
It restarted every service again and overwrote the rollback target with the running release.

### What changed
A release that is current and was restarted has a done key; a second flip says so and stops. Part of plan 304 phase 4.

### Files
- `bin/engine/release.sh`

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: written for plan 304 phase 4.
