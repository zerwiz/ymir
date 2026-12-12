## agents · unversioned · 2026-12-12 — a false done is the arm's verdict, so the sweep does not overwrite it

### Why
bin/agents/eindri-liveness.sh closes a record it should not judge by closed_claim(), whose word set was done|failed|needs-decision|paused. `false-done` was missing, so a record the arm itself had corrected was treated as live, judged, and re-written as `failed: [liveness] the pane held no agent` — the arm fresh verdict replaced by a vaguer one. Measured on the heart 2026-12-12: 13 finished review errands read `failed:` after the arm had corrected them.

### Files
- `bin/agents/eindri-liveness.sh`
- `bin/agents/tests/test_liveness_sweep_closed.sh`

### Rework 1 (2026-12-12) — the two items a judge raised

The set this note added was still written four times, and only two copies carried `false-done`, so `check <id>` went on
judging a record the arm had closed; and naively teaching the archive the same word would have moved a record the helm
still owes a rework. Both are answered in `unversioned-2026-12-12-the-terminal-word-set-is-written-once.md`, which owns
that record: the list is now declared once and read by `closed_claim()`, `judge()`, `correct()` and the archive, and
`false-done` is kept out of the archive on purpose.
