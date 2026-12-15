## engine · unversioned · 2026-12-15 — the pin stays on the RULES/59 candidate until it merges

A scheduled update and Eir's mend moved machines from the candidate release back to `main` within hours, because
nothing recorded that they had been enrolled. The interim was a hand-set `YMIR_RUNTIME_BRANCH` line.

### What changed

- `bin/engine/runtime-candidate.sh` (new) writes, shows and clears `<home state>/runtime-candidate`.
- `bin/engine/candidate-lib.sh` (new) resolves the branch: the marker, else `YMIR_RUNTIME_BRANCH`, else `main`.
- `runtime-deploy.sh`, `runtime-seat.sh` and `pin-refresh.sh` follow it. The deploy clears a merged marker, and marks
  and pages one whose branch is gone. The seat never records a candidate in `runtime.env`.

Test: `bin/engine/tests/test_runtime_candidate.sh`.
