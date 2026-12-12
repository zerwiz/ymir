## agents · unversioned · 2026-12-12 — a report table is not a claim, so the sweep leaves the warden alone

### Why
bin/agents/eindri-liveness.sh decided a record held a claim when its status file held ANY non-empty line. The queue-warden rewrites its status as a report table every ten minutes (its last line is `merges<TAB>0`), so the sweep judged a dead pane, wrote done: from a month-old report, the arm corrected that to false-done, the sweep appended failed:, and the helm was woken on every cycle — all night, every night, at ten-minute intervals. has_claim() now asks whether the LAST line is `<word>: ...` for one of the words the briefs use; a stamp line or a report table claims nothing.

### Files
- `bin/agents/eindri-liveness.sh`
- `bin/agents/tests/test_liveness_sweep_closed.sh`
### Proof

- `bin/agents/tests/test_liveness_sweep_closed.sh` gains a record whose status is a report table:
  with the change it is counted among the 305 left alone and the pass judges 2 rows; on the code
  before it the same record is judged (3 rows) and the case fails.

## CHANGE LOG

- **2026-12-13** — written with the fix, measured against the queue-warden's own record.
