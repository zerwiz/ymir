## seat · unversioned · 2026-12-15 — the arm, the ward and Saga read the candidate marker

`arm-pin-lib.sh`, `armpin.sh`, `runtime-pinned-guard.sh`, `trouble.py` and `runtime_pin_branch()` now read the marker.
The ward accepts `main` as a release's local branch name whatever it was built from. Saga's head shows the marker
under HELM, and says when it is stale.

Test: `bin/engine/tests/test_runtime_candidate.sh`.
