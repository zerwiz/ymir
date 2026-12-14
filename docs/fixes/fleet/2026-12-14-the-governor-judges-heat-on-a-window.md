## fleet · unversioned · 2026-12-14 — the governor judges heat on a window, not on one reading

### Why

An 8-core turbo CPU swung from 66 to 96 °C within seconds at load 2 to 4. The governor read one instant value, so a
one-second spike refused every new worker on an idle machine (P-0080).

### What changed

`bin/fleet/room_measure.py` keeps the samples of the last 60 s in one small state file
(`~/.local/state/ymir/governor-heat.json`) and reports their mean as `temp_c`; the instant reading is `temp_now_c`.
A reading of 80 °C or more with too little history is sampled four more times, 1.5 s apart, before it is judged. The
limits did not change. The measurement runs on the machine measured, so machines read over ssh get the same.

### Test

`bash bin/fleet/tests/test_room_governor.sh`: a spike among cool samples does not hold, a sustained hot window does.

### Files

`bin/fleet/room_measure.py`, `bin/fleet/room.py`, `bin/fleet/tests/test_room_governor.sh`,
`docs/features/fleet-control-and-the-board.md`
