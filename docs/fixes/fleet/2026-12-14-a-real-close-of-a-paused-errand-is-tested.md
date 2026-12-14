## fleet · unversioned · 2026-12-14 — a real close of a paused errand is tested

### Why

The only test of `governor.sh chill forget` matched the entry by its name. A real close passes the errand id and its
worktree, and a worker standing below that worktree has another name, so the worktree match was never run.

### What changed

Tests only. `test_room_governor.sh` drops an entry by errand id and worktree and leaves another errand's entry.
`test_eindri_exit_worktree.sh` shows `eindri-control.sh exit` doing so before the pane closes.

### Test

`bash bin/fleet/tests/test_room_governor.sh` and `bash tests/test_eindri_exit_worktree.sh`. The new cases fail with
the worktree match broken, and the exit cases also fail with the exit's call removed.
