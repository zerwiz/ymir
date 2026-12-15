## agents · unversioned · 2026-12-14 — a held errand is placed where there is room, by itself

### Why

The Allfather, through Rödd, 2026-12-14: *"stop being bounded by herdr panes. Use the fleet's actual hardware … run
errands across the real machines by core count, not pane count, and put a fleet-capacity scheduler in place so this
never needs asking again."*

When the governor held a machine, `eindri-start.sh` refused with exit 3 and printed the name of a machine with room.
A helm then carried each brief to that machine's arm holder by hand. Running `eindri-start.sh` over ssh does not help:
an ssh shell has no herdr session, so it cannot seat a worker (P-0092).

A second fault sat in the same door. For a project other than Ymir, the worktree was made before the governor ran, so a
held machine left an unused worktree behind.

### What changed

- `bin/agents/eindri-place.sh` (new) does the placing:
  - `place` asks `room.sh place` for the machines with room, roomiest first. It writes the brief onto the first one's
    state shelf over its road, then hands that machine's arm holder one command through `arm-send.sh`.
  - If that machine has no road, no arm holder, or no answer, the next machine is tried.
  - If no machine has room, it prints one line and exits 3. Nothing loops.
  - The placing machine's record, `eindri-placed/<errand>.meta`, names the machine (`machine=`) and every machine
    tried (`tried=`).
  - `take` is the receiving arm holder's command. It seats the errand with that machine's own `eindri-start.sh`, with
    the caller's flags and the original sender, and tells the sender the outcome in one line.
  - The far side needs only `hoard-lib.sh` to receive a brief, so a machine on an older pin still gets it.
- `bin/agents/eindri-start.sh`:
  - When the governor holds, it hands the errand to `eindri-place.sh place`. The errand carries the project's registry
    id, the flags the caller gave, the machines already tried (`YMIR_PLACE_TRIED`, consumed here) and a sender that
    names its machine. A machine that holds when its arm holder runs `take` therefore passes the errand on, never back.
  - `YMIR_PLACE=off` refuses as before.
  - The governor now runs before the worktree is made.
  - A project outside the registry is not placed, and the refusal says so.

### Test

`bash bin/fleet/tests/test_fleet_placement.sh` runs 27 cases. Among them:

- a held machine places the errand on the roomiest machine;
- a machine whose arm holder refuses passes it on;
- when every machine holds, it prints one line, exits 3 and asks no arm;
- the far side seats the errand as it was sent, with the original sender;
- the far side passes it on and never sends it back;
- a report on the far side resolves to the sender's pane on the first machine;
- `eindri-start` leaves no worktree when it places.

Before this change the file did not exist. `test_room_governor.sh` (44 cases) runs its eindri-start case with
`YMIR_PLACE=off`. Gate: `bin/gates/checks.d/9331-fleet-placement.sh`.

### Files

`bin/agents/eindri-place.sh`, `bin/agents/eindri-start.sh`, `bin/fleet/tests/test_fleet_placement.sh`,
`bin/fleet/tests/test_room_governor.sh`, `bin/gates/checks.d/9331-fleet-placement.sh`,
`docs/features/fleet-control-and-the-board.md`
