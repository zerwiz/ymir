## pi · unversioned · 2026-12-12 — a council seat can sit on the Claude Code CLI

### Why

Every council seat ran on `pi`. A seat could not run on the Claude Code CLI.

### What changed

- The stack row takes an optional `harness: pi|claude`. No `harness` means pi. A claude row takes an Anthropic model
  only (`bin/pi/logretta_claude.py`, `.pi/extensions/logretta/stack.ts`).
- `logretta-panes.sh up` starts a claude seat through `logretta_claude.py seat`: read tools only, no project or user
  settings or contract files, the figure's persona and a council charter as appended system prompt.
- The seat hears the room through a tap that types the line into its pane (`bin/agents/eindri-send.sh`). It answers
  through Claude Code's `Stop` hook, which appends to the same room record with `room.sh`.
- `logretta_seat.py --harness claude` runs a claude seat in `divide` and `sortie`.
- The pi launch line now also passes `YMIR_HOME` to the pane, so both seats of one council read one home.

### Proof

`bin/pi/tests/test_logretta_claude.sh` (4 cases) with stubs for `herdr`, `claude` and the pane road: the stack rules,
both launch lines, a claude seat from typed line to room record, and a sitting's claude answer.
`.agents/tests/logretta.test.sh` covers the stack parser.

Not proven here: a live two-seat room with real models.

## CHANGE LOG

- **2026-12-12** — written with the change.
