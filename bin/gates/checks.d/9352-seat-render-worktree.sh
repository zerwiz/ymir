#!/usr/bin/env bash
# seat-render-worktree — seat files rendered from a worktree name the pin (P-0139).
gate seat-render-worktree "a render from a worker worktree never points the seat's files into it" \
     bash "$ROOT/bin/agents/tests/test_seat_render_from_worktree.sh"
