## agents · unversioned · 2026-12-12 — a false done is the arm's verdict, so the sweep does not overwrite it

### Why
bin/agents/eindri-liveness.sh closes a record it should not judge by closed_claim(), whose word set was done|failed|needs-decision|paused. `false-done` was missing, so a record the arm itself had corrected was treated as live, judged, and re-written as `failed: [liveness] the pane held no agent` — the arm fresh verdict replaced by a vaguer one. Measured on the heart 2026-12-12: 13 finished review errands read `failed:` after the arm had corrected them.

### Files
- `bin/agents/eindri-liveness.sh`
- `bin/agents/tests/test_liveness_sweep_closed.sh`