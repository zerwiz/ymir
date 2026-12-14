## fleet · unversioned · 2026-12-14 — the governor test cannot seat a real worker

### Why

Case 6 of `bin/fleet/tests/test_room_governor.sh` ran the real `eindri-start.sh`. When the governor did not refuse, it
seated a live worker; three were seated on a machine already at its limit.

### Now

Stand-ins for `herdr` and `tmux` come first on PATH in that case, and a second run with the governor off proves a seat
attempt reaches only them.

### Verified

`bash bin/fleet/tests/test_room_governor.sh`: 45 passed, and the live agent count was unchanged.

### Files

- `bin/fleet/tests/test_room_governor.sh`
