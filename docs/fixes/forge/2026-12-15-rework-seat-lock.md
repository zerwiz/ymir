## forge · 2026-12-15 — one (PR, head) seat lock in rework-spawn

### Why

Two callers of `bin/forge/rework-spawn.sh` at once for the same pull request and head could both pass the
live-errand check and seat two workers in one worktree (P-0192). The live-errand check, attempt count and seat now
sit in one critical section under a per-(PR, head) lock, so a second caller waits and then sees the first caller's
attempt instead of seating another worker.

### Files

- `bin/forge/rework-spawn.sh`
- `bin/forge/tests/test_rework_spawn.sh`

### Test

`bash bin/forge/tests/test_rework_spawn.sh`.
