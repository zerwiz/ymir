# Doors run from the pin read the home's state and the project clone, not the release

**Symptom.** These faults were measured on a dev seat on 2026-12-14. Each door had been run from the pin
(`~/ymir-runtime`, which links to `releases/<sha>`):

1. `bin/seat/seat-reap.sh` reported the arm watcher as *"DOWN, not beaten for 1599564s"*. It was reading a
   heartbeat from 2026-11-25 in `<release>/state`. The home's `state/.watch.heartbeat` was fresh.
2. `bin/forge/gather.sh` said *"no local branch eindri/<id>"* for a branch that existed in the project clone.
3. `bin/agents/eir-doctor.sh check`, run from inside a pi, reported `pidoor` as broken with *"not the door pass"*.
   `env -u YMIR_PI_DOOR bin/agents/eir-doctor.sh check` read `pidoor` ok.
4. After `ymir_errand close` (that is, `eindri-control.sh exit`), Eir's `seatreap` still reported the closed seat.

**Root cause.** All four come from one class of fault: a door decides where its state or its repository is from
the tree it runs in. From the pin, that tree is a release: a clone made to *run*. Its `state/` is frozen scratch,
and it holds none of the errand branches.

- `seat-reap.sh`, `seat-adopt.sh` and `seat-audit.sh` read only `${BROKK_STATE_OVERRIDE}`, `$BROKK_HOME/state` and
  `$ROOT/state`. With `BROKK_HOME` unset, both of the last two are the release.
- `gather.sh` and `gather-notice.sh` took the checkout they live in as *the repository*.
- `eir-doctor.sh` used `YMIR_PI_DOOR` as the override for the door's path. The pi door exports that same name
  as its verdict (`pass`) into every pi it starts.
- `eindri-control.sh exit` never cleared the `.<id>.idle-since` marker that `seat-reap.sh` stamps.

**Fix.**

- **State.** Every door that falls back to `$BROKK_HOME/state` now asks the home's state dir first, resolved
  by `bin/vault/hoard-lib.sh` (`hoard_state_dir`). This covers `seat-reap.sh`, `seat-adopt.sh`,
  `seat-audit.sh`, `eindri-arm.sh`, `eindri-dispatch.sh`, `brokk-lease.sh`, `gather.sh` and the Nornir jobs
  `daily-briefing`, `memory-housekeeping`, `observer` and `skillopt-sleep`. The multi-shelf readers add the
  home as a shelf. The single-shelf writers use override → home → tree, as `einherjar-spawn.sh` already did.
- **Root.** A new library, `bin/forge/release-clone-lib.sh`, says whether a checkout is a release
  (`.release-proved` or `.release-adopted`). It then finds the project clone with the same origin: first the
  caller's working tree, then the registry's clone (`bin/agents/project-target.sh`). `gather.sh` uses that
  clone, or refuses and names the release and `GATHER_REPO`. `gather-notice.sh` does the same, and with
  `--check` it names the release; it still exits 0.
- **Pi door.** The path override is now `YMIR_PI_DOOR_BIN`. `YMIR_PI_DOOR` stays the door's own mark on the
  processes it starts.
- **Close.** `eindri-control.sh exit` clears `.<id>.idle-since` on every shelf an errand's records can be on:
  the override, the home's state, the seat's own state and the tree's state.

**Verification.** Each of these tests fails on the old code and passes on the new:

- `bin/seat/tests/test_seat_reap.sh` (the pin case: a stale release heartbeat beside a fresh home heartbeat)
- `.agents/tests/gather.test.sh` (from a release: the caller's clone is found, or the release is refused by name)
- `bin/forge/tests/test_gather_notice.sh` (the same for the notice)
- `bin/agents/tests/test_eir_bounds.sh` (`pidoor` with `YMIR_PI_DOOR=pass` set)
- `tests/test_eindri_exit_worktree.sh` (the exit clears the marker on the home's shelf and the seat's shelf)

**Guard.** The seat-reap tests now pin `YMIR_HOME` to a throwaway home, so the real home's state can never enter
the fixture. `gather.test.sh` also copies `github-reach-lib.sh`. Its absence had already broken the whole road
case of that suite.
