## agents · unversioned · 2026-12-14 — a seat's files never name a worker's worktree

Run from a worker's worktree, `seat-identity` rewrote the seat's own files to point into that worktree, so every later
session on the seat loaded a branch's role file.

### What changed

- `bin/agents/seat-identity.sh`: from a tree under `.yggdrasil/`, the role file (and the core's fallback) is taken
  from the pinned runtime, when the pin is there.

Test: `bin/agents/tests/test_seat_render_from_worktree.sh`.
