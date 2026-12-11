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
- The chair has its OWN allowance (2026-12-11). It was handed the same `--max-chars` the seats spend from, so once the
  seats had spent `max_total_chars` the chair's verdict was refused with exit 6 — and the run then watered the well
  with an empty verdict and exited 0. The seats keep the shared budget; the chair draws on `spent-chair`, of the same
  size, exactly as the extension's arbiter round calls `runRound` afresh. A chair that returns nothing now writes a
  line into the room, skips `water()`, and exits 5.

### Proof

`bin/pi/tests/test_logretta_seat.py` (5 tests) and `bin/pi/tests/test_logretta_council.sh` (2): the second reproduces
the judged fault with a stack of `max_total_chars: 100` — the seats spend the whole budget and the chair still rules —
and then makes the chair silent and requires the refusal.

Live, on a scratch home with real models: `divide` and `sortie` each spent `spent-seats=4000` of `max_total_chars:
4000` and still produced a verdict (`spent-chair=2371` and `1604`), and each seat quoted `bin/seat/runtime-roots.py:211`
from its own pane.

## CHANGE LOG

- **2026-12-11** — written with the change.
- **2026-12-11** — an Eindri (errand council-fix-shim-pi-council), reworking PR #1044's item 3: the chair draws on its
  own allowance instead of the seats' `max_total_chars`, and a chair that returns nothing refuses the sitting (a room
  line, no `water()`, exit 5) instead of reporting success over an empty verdict.
