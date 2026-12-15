## fleet · unversioned · 2026-12-15 — PR 1256's placement counts only measured machines

PR 1256 (an errand the governor holds is placed on the machine with the most room) conflicted with main in
`bin/fleet/room.py`. Main had added `measured()`: a fleet row from an older release carries no `free_cores`, its
"room" was a fixed worker count, so it is never picked and its host is named in `unmeasured_hosts`. The branch had
replaced `best_elsewhere()` with `score()` and `placements()`.

### What changed

- `placements()` keeps the branch's score and ordering, and now also skips a row that is not `measured()`, so the
  new placement road never sends an errand to a machine nobody measured. `best_elsewhere()` takes the first placement.
- The governor's refusal again names `unmeasured_hosts`, as main does.
- `test_room_governor.sh` keeps main's heat state and stand-in seat tools, with the branch's `YMIR_PLACE=off`.

Test (after the merge): room and governor 56/0, fleet placement 27/0.
