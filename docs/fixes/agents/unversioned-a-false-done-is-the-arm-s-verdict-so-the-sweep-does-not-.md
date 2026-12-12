## agents · unversioned · 2026-12-12 — a false done is the arm's verdict, so the sweep does not overwrite it

### Why
bin/agents/eindri-liveness.sh closes a record it should not judge by closed_claim(), whose word set was done|failed|needs-decision|paused. `false-done` was missing, so a record the arm itself had corrected was treated as live, judged, and re-written as `failed: [liveness] the pane held no agent` — the arm fresh verdict replaced by a vaguer one. Measured on the heart 2026-12-12: 13 finished review errands read `failed:` after the arm had corrected them.

### Files
- `bin/agents/eindri-liveness.sh`
- `bin/agents/tests/test_liveness_sweep_closed.sh`
### Second pass (rework of the judge's two items)

The judge on PR #1120 found the class half-mended: the terminal words were written out in four
readers of this one file, and the change had moved two. So the words are now named once, at the top
of the file, and every reader asks the same three predicates:

- `terminal_claim()` — done, failed, needs-decision, paused, false-done. Asked by `closed_claim()`
  and by `judge()`, so `eindri-liveness.sh check <id>` on a false-done record prints SKIP and exits
  0 instead of printing a DEAD row and exiting 3.
- `standing_claim()` — the verdict a sweep may never overwrite (done, needs-decision, paused,
  false-done; `failed` is left out because that word is the sweep's own inference). Asked by `correct()`.
- `owed_claim()` — terminal and still owed to a person (needs-decision, paused, false-done). Asked by
  the archive, so a false-done record older than the archive age stays exactly where it stayed before
  this change: it waits on the helm's rework.

New test cases: a named false-done record is SKIPped and exits 0; an old false-done record is not
archived. Both fail on main's script (named record judged DEAD, exit 3; record archived), and the
suite is 16/16 ok with the change.

### Third pass: `resolved` is a word the arm knows and the sweep did not

The arm ends an errand on `done:`, `resolved:`, `failed:` or `false-done:` (ERRAND_ENDED_PREFIXES in
`src/ymir_runtime/watch.py`). The sweep's set had no `resolved`, so a record corrected to `resolved:`
looked live to it and drew a fresh `failed: [liveness]` within the minute — measured 2026-12-12 on
`rework-1114-a019338`, where a rework of an already-merged PR was corrected and re-opened at once.

`resolved` is now in `terminal_claim()` and `standing_claim()`, and the test has a case: a record
whose last line is `resolved:` is counted among the records left alone and is not judged (3 rows
before the change, 2 after). This is the judge's own point on #1120 taken to the two files: a word the
arm knows and the sweep does not is a record that gets re-opened.
