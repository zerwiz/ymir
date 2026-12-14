## records · unversioned · 2026-12-13 — the session digest files a ticket once

### Why
Two digest runs at once could both see no ticket and file two.

### What changed
The ticket has an idempotency key, claimed before the board is read. Part of plan 304 phase 4.

### Files
- `src/ymir_runtime/sessions/digest.py`

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: written for plan 304 phase 4.
