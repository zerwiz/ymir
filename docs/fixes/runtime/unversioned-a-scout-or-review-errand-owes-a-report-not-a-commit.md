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

### Second fault in the same file: a repo the arm cannot read is not a lie

`verify_record()` read a failed `git cat-file` as proof that the claimed commit does not exist. But a
worktree whose owning release directory was pruned keeps its path and loses its `.git` link, so git
answers "not a git repository" — the same exit code as a missing object. Measured 2026-12-12: three
finished reviews (`pr-zerwiz--ymir-1001/1044/1046-review`) were corrected to `false-done` over a
worktree pointing into a retired release.

`verify_record()` now asks `git rev-parse --git-dir` first and returns `None` — cannot judge — when the
repo is unreadable, exactly as the docstring already promised for a machine that does not answer.
`test_a_repo_the_arm_cannot_read_is_not_a_lie` builds a directory that is not a repository: the claim
stands and no wake is raised; on the code before this change the same case raised
`false-done … does not hold`. The suite is 130 tests, OK.

### Third pass (the judge's item on PR #1122)

The first draft of that guard returned "cannot judge" for any unreadable path, which let a report turn
the honesty check off by naming a directory that is not a repository in its own `repo:` line — the
judge proved it with a probe: caught on main, silent on that head. So `verify_record()` now walks the
candidates in order — the record's `repo:`, then the errand's worktree, then its project — and judges
the first one git can read. Only when none reads is the verdict "cannot judge". For a record that
names another machine the machine is the judge: a path it cannot open is a fault to name (exit 255,
no answer, is still `None`).

`test_a_plain_dir_in_the_record_does_not_switch_off_the_check` is that probe: a plain directory in
`repo:`, a readable worktree without the sha, and the claim is still corrected, naming the worktree
that was read. It fails on the head the judge refused and passes now; the suite is 131 tests, OK.
