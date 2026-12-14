## agents · unversioned · 2026-12-13 — the breaker door answers --help before anything runs

### Why
The whole-tree gate "every bin script answers --help" was red: `bin/agents/breaker.sh` had no standard help line.

### What changed
The door carries the line `bin/gates/help-line.py` writes. The verbs are listed in its header.

### Files
- `bin/agents/breaker.sh`

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: written for the red gate on the breaker's pull request.
