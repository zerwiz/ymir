## agents · unversioned · 2026-12-13 — a loop that repeats itself, spends too much or acts twice is stopped below the agent

### Why
Plan 304 phase 4. Workers had a timeout and a heartbeat, but no repetition detector, no cost cap and no key on most
side effects. A judge that could not be seated was tried on every pass without end, and "Still red" was posted on every
pass of the issue watch.

### What changed
- `src/ymir_runtime/breaker.py` (door `bin/agents/breaker.sh`): idempotency keys, a run cap of three, a daily cost cap,
  the no-progress rule and the five terminal reasons.
- The session scanner's driver now also yields a hash of each call's arguments and the response's usage, so the
  detector reads sessions through the scanner's one reader. pi, Claude and Codex sessions are read; OpenCode is not.
- `bin/model/catalog.sh --price` answers a model's price from pi's own catalogue files.
- Wired: the stall sweep, the fix-worker seating, the judge seating, the issue watch, the answer door's issue comment,
  the session digest's ticket, the dispatch clock, the release flip, the terminal act and the wake queue writer.
- A flip to the release already running and restarted is a no-op and no longer overwrites the rollback target.

### Not wired
- **The open part:** the merge door (`bin/agents/pr-seal.sh`) and the judge's comment door (`bin/forge/judge-merge.sh`)
  are not wired, so a re-run merge is not yet a keyed no-op. A worker does not edit the gate that judges its work, because
  a worker that can edit it can weaken it. The permission guard refused the edit and the counsellor ruled that it
  stands. The helm adds the keys in its own pull request, judged before any seal.
- No gate row in `bin/gates/checks.d/` yet for the door test.
- Gróa, Eir, the canary and the update loop record no terminal reason.

### Files
- `bin/agents/breaker.sh`, `src/ymir_runtime/breaker.py`
- `bin/agents/tests/test_breaker_doors.sh`, `src/ymir_runtime/tests/test_breaker.py`
- `docs/features/loop-breakers.md`, `docs/features/_catalogue/entries/06-108-loop-breakers.md`

## CHANGE LOG

- 2026-12-13 — Eindri sindri-plan-304-phase-4: named the feature page and its catalogue entry.
- 2026-12-13 — Eindri sindri-plan-304-phase-4: said why the merge doors are unwired (the counsellor's ruling).
