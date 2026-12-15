## agents · unversioned · 2026-12-14 — closing an errand closes its pane

### Why
`ymir_errand close` calls `eindri-control.sh exit <errand-id>`, and the verb passed that id to `herdr pane close`,
which knows only pane ids. The refusal was swallowed, the exit reported the pane stopped, and finished panes stayed
on the board (P-0138). The exit now reads the pane from the errand's record and closes it while it still stands in
the errand's worktree, so a pane id given to another seat is left alone.

### Files
- `bin/agents/eindri-control.sh`
- `bin/agents/tests/test_control_exit_closes_pane.sh`
