## agents · 2026-12-15 — one errand lifecycle record, written through one door

### Why

An errand's life was spread across a pane, a status log, a supervisor claim, a governor paused list, a desk
inventory and an idle marker. Each door read a different fact, so a closed errand could be re-seated, resumed,
reported as a lost hand or ping-ponged with the arm (P-0034, P-0035, P-0082, P-0138, P-0155, P-0179, P-0198).

The one record is now `state/errands/<id>.life`, an append-only file of `<utc>\t<event>\t<detail>` lines, written
only by `bin/agents/eindri-control.sh` (`life` / `exit`). Spawn and acclaim append `seated` and `reported` through
that same door; `closed` is terminal and a hand-close is `closed-by-hand`.

`bin/agents/eindri-handoff.sh` skips an errand whose record is reported/closed and clears its idle look; `reply.py`
reads the record when deciding a pane's errand has finished and never answers a receipt with another receipt.

### Files

- `bin/agents/eindri-control.sh`
- `bin/agents/einherjar-spawn.sh`
- `bin/agents/eindri-acclaim.sh`
- `bin/agents/eindri-handoff.sh`
- `bin/agents/reply.py`
- `bin/agents/tests/test_errand_lifecycle.sh`
- `bin/agents/tests/test_reply.sh`
- `bin/agents/tests/test_control_exit_closes_pane.sh`

### Test

`bash bin/agents/tests/test_errand_lifecycle.sh` and `bash bin/agents/tests/test_reply.sh`.
