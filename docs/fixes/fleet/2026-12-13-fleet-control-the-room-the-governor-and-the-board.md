## fleet · unversioned · 2026-12-13 — fleet control: every machine's room, a governor that holds new work, and the board

### Why

the Allfather, 2026-12-13: *"We need fleet control, so we don't kill any computer because we have too many
workers. If a computer gets overloaded we need to chill it down."* and *"We need to build so the agents in the fleet
look at a status board in Bilskirnir and report their work so others know. And also how much room there is on the
computer."* (plan 419 parts 6 to 8).

Measured that day: one dev machine at load 72 on 16 cores and 93 to 99 °C with 27 Claude processes; the heart with 16
Claude processes on 11 GB and its swap 73 % full; a 17-hour training job on the forge. Cloudroom threads were never
counted by anything. `bin/agents/builder-budget.sh` counted only herdr builders, its number was unset everywhere, and no
start road refused on it. Two workers took the same task the same day, because a free-form task had no claim key.

### What changed

- **`bin/fleet/room_measure.py`** measures one machine from `/proc` and `/sys`: cores, load, the hottest CPU sensor,
  memory, swap, disk, every GPU (NVIDIA and AMD), and every agent: each harness root process, sorted as a Cloudroom
  thread (`ROOM_THREAD_ID` in its environment, else its executable names Cloudroom), a Ymir worker (it stands in
  `/.yggdrasil/`) or other — a word in some argument never makes a seat a thread. Self-contained, so it is piped over
  ssh to a machine whose pin does not carry it yet.
- **`bin/fleet/room.sh`** (`room.py`): this machine, `--fleet` (every machine in the home's registry with a builder
  budget and a road, measured in parallel, cached 60 s, a silent machine named), and `board` (the room plus every claim).
  The verdict is written once in `room.py`: a machine HOLDS new workers past 1.25 load per core, 90 °C, under 10 %
  memory free, 60 % swap, or at its budget of workers (Cloudroom threads plus Ymir workers). A heavy job uses its own
  column (1.0 per core, 88 °C, 15 % free, 75 % swap) and is not held by the worker count. Each limit can be set per
  machine in the registry (`hosts.<host>.governor`).
- **`bin/fleet/governor.sh`**: `check [--heavy]` (exit 0 room, 3 hold with the reasons and the fleet machine with the most
  room, 4 not measured), `start <task key>` (the room check, then `claim.sh take`: what a Cloudroom thread runs before it
  takes work), `log`. Every hold is appended to `<state>/governor.log`. `YMIR_GOVERNOR=off` skips it, printed and logged.
- **`bin/agents/eindri-start.sh`** asks the governor before it makes a worktree or a pane, and refuses with exit 3 on a
  holding machine. New `--claim <key>` claims one more task key before seating.
- **`bin/heavy-slot.sh`** waits while the governor holds heavy jobs, says why every minute, refuses with `--no-wait` or
  `--wait-max`, and after 900 s (`YMIR_GOVERNOR_WAIT_MAX`) runs and says it ran past the governor: an update road that
  never moves is a worse outage than a hot machine.
- **`bin/agents/claim.sh`**: a `task:<slug>` key for any task named in words; `report <key> --progress --pct --waiting --pr
  [--done]` (only the holder; `--done` closes a `task:` or `job:` key only; shipped when done, when a PR is named, or
  every 5 minutes at most); `take` records the
  machine and the Cloudroom thread and accepts the board's fields (`--field task=… repo=… branch=…`); inside a Cloudroom
  thread the seat is `<host>:<thread>`, so two threads on one machine are two holders.
- **`bin/fleet/tell-all.sh`** (`tell_all.py`): stop, pause, resume, report or any line to every agent, or every agent on
  one machine. Herdr panes through `eindri-send.sh`, Cloudroom threads through `room-cli thread tell`, a machine whose
  panes cannot be listed through `arm-send.sh`; every target is reported (sent, handed, failed, not sent and why).
  `--dry-run` lists the targets.
- **`bin/time/saga-head-core.md`**: one line every worker reads — `governor.sh start` before work, `claim.sh report` while
  working.
- The home's registry got provisional budgets where none were set (8, 4 and 4 on three machines), marked provisional
  until the Allfather sets his own; a budget already recorded was left as it was.
- Tests that seat stand-in workers or run heavy jobs set `YMIR_GOVERNOR=off`, so a loaded test machine does not fail them.

### Test

`bash bin/fleet/tests/test_room_governor.sh` — 34 cases on a throwaway home and fixture measurements: the verdicts and
their reasons, the machine named elsewhere, the unmeasured machine, how an agent is classified from a fake `/proc`,
governor start and a second taker refused, report and done, `--done` refused on a `pr:` key, a claim's stamp read under
DST, the board, tell-all's targets with a silent machine and an unlisted one, and eindri-start refusing on a held
machine. Also green: `tests/test_claims_ledger.sh` (31), `bin/agents/tests/test_sender_direct.sh` (48),
`bin/engine/tests/test_heavy_slot.sh` (20), `bin/agents/tests/test_builder_budget.sh` (9),
`bin/time/tests/test_saga_head.sh` (42). Live: `room.sh --fleet` measured all four machines over their roads;
`tell-all.sh --dry-run report` listed 67 agents across them and sent nothing.

### Files

- `bin/fleet/room_measure.py`, `bin/fleet/room.py`, `bin/fleet/room.sh`, `bin/fleet/governor.sh`, `bin/fleet/tell_all.py`,
  `bin/fleet/tell-all.sh`, `bin/fleet/tests/test_room_governor.sh`
- `bin/agents/claim.sh`, `bin/agents/eindri-start.sh`, `bin/heavy-slot.sh`, `bin/time/saga-head-core.md`
- `bin/agents/tests/test_sender_direct.sh`, `bin/seat/tests/test_seat_launch_and_names.sh`,
  `bin/gates/tests/test_opencode_launcher.sh`, `bin/engine/tests/test_heavy_slot.sh`,
  `bin/engine/tests/test_update_loop_pin_road.sh`, `bin/engine/tests/test_update_loop_proof.sh`,
  `bin/forge/tests/test_local_ci.sh`
- `docs/features/fleet-control-and-the-board.md`

