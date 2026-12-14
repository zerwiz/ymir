## fleet · unversioned · 2026-12-14 — the roomiest machine is chosen by cores, memory and heat

### Why

The governor named "a machine with room" by its share of free cores alone. A machine with idle cores but little free
memory, or one running near its heat line, ranked as high as a quiet one. A held errand now goes to the machine the
governor names (bin/agents/eindri-place.sh), so the choice must weigh every reading the governor already judges. The
Allfather, 2026-12-14: *"by core count, not pane count"*.

### What changed

- `bin/fleet/room.py`:
  - `score()` gives each machine one number. It starts from the machine's free cores. It is discounted when free memory
    is low, and discounted again the closer the machine runs to its heat line. A reading nobody measured counts as half.
    The worker count is never read.
  - `placements()` lists every machine with room, roomiest first. `governor.sh check` names its first entry as
    `elsewhere`.
  - The new verb `place [--exclude a,b] [--heavy] [--json]` exits 3 when no machine has room.
- `bin/fleet/room.sh place` is the door to that verb.

### Test

`bash bin/fleet/tests/test_fleet_placement.sh` checks the ranking:

- With equal free cores, the cooler machine with more free memory ranks first, even though it runs five workers and the
  other runs none.
- Twice the free cores outrank a little more memory.
- A machine short of free cores is not offered.
- `--exclude` passes over a machine already tried.
- The governor names the same machine.

`test_room_governor.sh` (44 cases) now expects that cooler machine in its `elsewhere` case.

### Files

`bin/fleet/room.py`, `bin/fleet/room.sh`, `bin/fleet/tests/test_fleet_placement.sh`,
`bin/fleet/tests/test_room_governor.sh`
