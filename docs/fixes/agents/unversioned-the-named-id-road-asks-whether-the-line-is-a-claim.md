## agents · unversioned · 2026-12-12 — the named-id road asks whether the line is a claim

### Why
PR #1129 taught has_claim() that a report table is not a claim, but a caller that names an id by hand (eindri-liveness.sh check <id>) skipped has_claim() entirely and judged the record anyway: the queue-warden still drew one correction per cycle after the table rule landed, because correct() only refuses to overwrite a STANDING claim, and `merges<TAB>0` is not one. judge() now asks claim_line() itself, so every road into it asks the same question.

### Files
- `bin/agents/eindri-liveness.sh`
- `bin/agents/tests/test_liveness_sweep_closed.sh`
### Proof

- `bin/agents/tests/test_liveness_sweep_closed.sh`: `check table1` on a record whose status is a report
  table prints `SKIP — not a claim` and exits 0; before the change it prints `DEAD` and exits 3 (both
  cases fail on the code before it). Suite: 20 ok, 0 failed.

## CHANGE LOG

- **2026-12-13** — written with the fix, after the table rule from #1129 left this road open.
- **2026-12-13** — the code comment above judge()'s claim_line() check said *seats() filters named ids too*, which
  was false: seats() passes a named id straight through. Reworded to say that, so the comment matches the code.
  Source: the judge's item on pull request 1131.
