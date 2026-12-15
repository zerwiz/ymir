## fleet · 2026-12-15 — the governor drops a closed errand from its paused list

### Why

A worker stopped with SIGSTOP outlived the close of its errand and the governor's next chill pass sent it SIGCONT,
so a closed errand ran again (P-0179). `bin/agents/eindri-control.sh exit` already calls `chill forget`; the
governor now also reads `state/errands/<id>.life` on every pass and drops and kills any paused entry whose errand
is closed, whatever door closed it.

### Files

- `bin/fleet/chill.py`
- `bin/fleet/tests/test_room_governor.sh`

### Test

`bash bin/fleet/tests/test_room_governor.sh`.
