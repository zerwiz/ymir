## fleet · unversioned · 2026-12-14 — the governor judges measured headroom, and chills running work

### Why

The Allfather, 2026-12-14: *"The limits we have now are hard limits. That is not the right way."* The governor held a
16-core desk at load 5.9 only because 15 workers passed a fixed count of 4, while a machine at 95 °C got nothing but
a refusal of new work: what already ran went on heating it (plan 419 parts 7 and 8).

### What changed

- `bin/fleet/room.py`: room is measured headroom: free cores (cores minus load5), memory, CPU and GPU heat, swap, and
  GPU memory for heavy jobs. The worker count is shown and never holds. A heavy job (`--heavy`) needs more than a
  light worker on every line; its swap line moved from 75 % to the light 60 %, so it is never looser.
- `bin/fleet/chill.py` (`governor.sh chill`, timer `governor-chill` in `config/units.yaml`, every minute): on a
  strained machine it pauses the youngest heavy worker (SIGSTOP of everything below its harness, so the pane and the
  agent's road stay alive), one per pass, and resumes it when the readings fall back. It never touches the arm holder,
  its session, an uncounted process, or anything during a desk call. A worker it cannot pause is named to hand over.
  Every act goes to the governor log, the board and the notice door. `governor.sh chill thaw` resumes all.
- `bin/fleet/room_measure.py`: each agent now says its start and whether it is at heavy work (a 0.5 s CPU sample, its
  memory, or a build-nice scope below it); the machine's chill state travels with the measurement, over ssh too.

### Test

`bash bin/fleet/tests/test_room_governor.sh`: 44 cases, 12 of which fail on the code before this change. A pause older than 15 minutes is lifted even while
memory stays low (a judge's finding on the first head). The chill
cases stop and resume real processes. Also green: heavy_slot 20, units 66, units_drift 9, saga_head 42,
sender_direct 48, builder_budget 9. Live on one forge machine: a test seat burning a core was paused and resumed with
the heat line forced to 1 °C.

### Files

`bin/fleet/room.py`, `bin/fleet/room_measure.py`, `bin/fleet/chill.py`, `bin/fleet/governor.sh`, `bin/fleet/room.sh`,
`bin/fleet/tests/test_room_governor.sh`, `bin/agents/eindri-start.sh`, `bin/time/saga-head-core.md`,
`.agents/config/units.yaml`, `docs/features/fleet-control-and-the-board.md`
