## runtime · unversioned · 2026-12-12 — a scout or review errand owes a report, not a commit

### Why
The arm read a `done:` against git and called "nothing committed" a false done. Its exemption list (scout, review, recon) was read from `meta.mode`, but bin/agents/einherjar-spawn.sh writes `mode=` for `kind=ship` only: a review errand is written as `kind=scout` with no `mode=` line. So every finished review was corrected to `false-done:`, then failed by liveness, and the heart woke on each one — on 2026-12-12 the queue held 92 such errands from a week of reviews.

### Files
- `src/ymir_runtime/watch.py`
- `src/ymir_runtime/tests/test_watch.py`
### What changed

- `_owes_no_commit(meta, record)` in `src/ymir_runtime/watch.py` reads `kind` as well as `mode`
  (and still honours a report whose record says `nothing`). Both "nothing committed" paths in
  `done_verdict()` ask it.
- Nothing else moves: a `kind=ship` errand that commits nothing is still a false done, and a ship
  errand's pushed-branch checks are untouched.

### Proof

- `test_a_scout_done_with_nothing_committed_is_quiet` and
  `test_a_review_done_on_a_branch_level_with_main_is_quiet` fail on the code before this change and
  pass after it; `test_a_ship_done_with_nothing_committed_is_still_a_check` passes on both, so the
  exemption did not widen.
- `PYTHONPATH=src python3 -m unittest ymir_runtime.tests.test_watch` — 129 tests, OK.
