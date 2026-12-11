## pi · unversioned · 2026-12-11 — a council seat can read, and the operator can watch it

### Why

`logretta-council.sh divide` and `sortie` ran every seat as `pi -p --no-tools` with a 120 s timeout and cut the answer at
2200 bytes. A seat asked to check the tree could not open a file. The stack's `timeout_seconds` and `max_total_chars`
were ignored. And the chair of `divide` read no returns: it kept only lines addressed to the operator, while the seats
address the chair.

### What changed

- New `bin/pi/logretta_seat.py`: one seat, `--tools read,grep,find,ls`, the prompt on stdin, the stack's timeout and
  the sitting's character budget.
- `logretta-panes.sh sit` raises one idle shell per seat (workspace `council-sitting`); each seat runs in its pane and
  prints what it reads and says. With no herdr the seats run in place. `down` closes both workspaces.
- The chair of `divide` is handed what the seats returned.

### Proof

`bin/pi/tests/test_logretta_seat.py`. Live: `sortie` and `divide` were run on a scratch home with real models; each
seat quoted lines it could only have read, from its own pane.

## CHANGE LOG

- **2026-12-11** — written with the change.
