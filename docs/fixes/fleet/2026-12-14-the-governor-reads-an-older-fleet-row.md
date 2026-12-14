## fleet · unversioned · 2026-12-14 — the governor reads an older fleet row without crashing

### Why

On a held machine `governor.sh check` died with `KeyError: 'free_cores'` in `best_elsewhere()`
(`bin/fleet/room.py`). The fleet document still held rows written by an older release, which had no `free_cores`.

### What changed

- `bin/fleet/room.py`: every key of a fleet row is read with `.get`. A row without measured headroom is unknown: it
  is never offered as the machine to go to, and `check` names it (`headroom unknown, not offered: …`, and
  `elsewhere_unknown` in `--json`). The room table shows such a row as `unknown`, not `room`.
- `bin/fleet/chill.py` reads no other machine's row, so it is unchanged.

### Test

`bash bin/fleet/tests/test_room_governor.sh`: one new case with an old-shaped row, which fails on the code before
this change.

### Files

`bin/fleet/room.py`, `bin/fleet/tests/test_room_governor.sh`
