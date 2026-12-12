## runtime · unversioned · 2026-12-12 — the arm judges a claim, not a report table

### Why
The arm's errand wake read any status line as a claim: for a record whose last line is a report table row it fell through to the dead-pane branch and raised a stale seat every cycle. _is_claim() now requires `<word>: ...` with a word the briefs write, checked only when a status line exists (a record with no status at all is still judged unspoken).

### Files
- `src/ymir_runtime/watch.py`
- `src/ymir_runtime/tests/test_watch.py`
### Proof

- `ymir_runtime.tests.test_watch.test_a_report_table_is_not_a_claim_of_life`: a record whose status is
  `merges<TAB>0` raises nothing. On the code before it the same record raises
  `stale: errand warden has no agent in wV:p1`. Suite: 132 tests, OK. A record with no status file at
  all is still judged unspoken (three existing tests guard that).

## CHANGE LOG

- **2026-12-13** — written with the fix.
