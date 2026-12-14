## runtime · unversioned · 2026-12-14 — finished work is no longer called false-done

### Why

The arm's done check woke the helm over work git could show:

- a merged pull request whose branch the merge had deleted;
- a fleet canary, whose brief forbids a commit;
- a worktree left on a detached HEAD, or on the pull request's own branch (a rework).

### Now

- A recorded commit that reached the base through a merge, written after the errand launched, is finished work. A commit
  on the base's own first-parent line is still "nothing committed".
- A commit that a branch of origin already holds counts as pushed, under any branch name.
- When the errand's branch carries nothing, the worktree's HEAD is judged.
- A `canary-` errand owes no commit.

### Verified

`python3 -m unittest ymir_runtime.tests.test_watch`: the seven new cases in `FalseDoneFalseAlarmTest` pass. One test in
`SessionOwnerTest` reads the live seat lock and fails on a seat whose arm is held.

### Files

- `src/ymir_runtime/watch.py`
- `src/ymir_runtime/tests/test_watch.py`
