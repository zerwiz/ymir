# The CPU power cap is a house door, and a hot machine's verdict names it

**Component:** fleet · **Date:** 2026-12-14 · **By:** Eindri `sindri-finish-the-governor-powe-44e56cf7`, for the helm

## What was wrong

A laptop part whose firmware leaves its package limit at 85 W (PL1) and 130 W (PL2) runs at 88 to 100 °C with the fans
near their stop. On a laptop part designed for far less, that held, paused and asked to hand over work again
and again, and the governor's reason was only "CPU at 91 °C (limit 90 °C)". The cause was the cap, which the governor
never read. The fix on the day was a hand-made system unit (35 W / 50 W, the package fell from 87 °C to 77 °C in a
minute at the same load); nothing in the house owned it, and nothing watched it drift.

## What changed

- **`bin/fleet/power-cap.sh`** is the door. `status` prints the package's PL1 and PL2, the live watts (two `energy_uj`
  readings over a short window), the temperature and the home's value for this machine. `apply` writes the home's
  limits where the user may write them (else it exits 3 and points at `install`). `install` prints the one sudo command
  that seats the boot unit and applies it now; it stores no password. `drift` exits 1 and says what differs.
- **Root runs and reads nothing the user can write.** The operator's values are read from the home at install time and
  baked into the unit. The unit travels inline in the printed command, so there is no temporary file to swap. At boot
  root runs `/bin/sh` writing sysfs, or a `ryzenadj` whose whole path is root's (any other is refused). A value changed
  in the home is seated by running `install` again; no advice anywhere says to run the house script under sudo.
- **The value is in the home**, `config/power-cap.yaml` (host → `pl1_w`, `pl2_w`, in either yaml form). Nothing in the
  public repository names a machine.
- **AMD.** An AMD kernel exposes `amd-rapl` zones with an energy counter and, today, no limit file; ryzenadj is the
  road when it is installed (`--stapm-limit`, `--slow-limit`, `--fast-limit`, in milliwatts). Where no writable limit
  exists, `status` and `apply` say so plainly and exit 0 (no ryzenadj probe is made as a writer, only `command -v`),
  and the governor still reports the temperature.
- **The MMIO view of the package is never the road.** `intel-rapl-mmio:0` is a second window on the same part (48 W /
  130 W where this was found) with no readable counter. It sorts before `intel-rapl:0` in some locales; the door and
  `room_measure.py` both skip it.
- **The governor reads the cap.** `room_measure.py` reports `power_cap` (`pl1_w`, `pl2_w`, live `watts`; null when the
  machine has no powercap zone). `room.py` ends a CPU heat reason, for a hold and for running work, with the cap, the
  live watts and the home's value, and says whether the limit is above it (run `install`) or already the home's value
  (the heat is the load). A machine from an older release reports no cap and keeps the old reason.

## Retiring the interim unit

A hand-made interim `/etc/systemd/system/ymir-power-cap.service` (35 / 50 W) stays until the door's own unit is seated.
The door's unit carries the same name, so the one line `bin/fleet/power-cap.sh install` prints replaces the interim
unit in place (with the home's values written into it). Nothing is left to
disable. The operator confirms with `bin/fleet/power-cap.sh status`, then notes it in the machine's `~/CHANGELOG.md`.

## Proof

`bin/fleet/tests/test_power_cap.sh` (fake sysfs root: Intel limits and live watts, both yaml forms, apply, dry-run,
drift, unwritable → exit 3, AMD with no limit file → exit 0, the ryzenadj road, the MMIO zone skipped, install, unit):
30 passed. `bin/fleet/tests/test_governor_cap_note.py` (the note above the home's value, at it, with no home value,
with no writable limit, from an older release, in the running-work reason, and the real measurement against a fake
sysfs): 10 passed. `bin/fleet/tests/test_room_governor.sh`: 53 passed. On the machine where this was found, `room_measure.py` reports
`{"pl1_w": 35.0, "pl2_w": 50.0, "watts": 35.0}`.

## CHANGE LOG

- **2026-12-14** — written by Eindri `sindri-finish-the-governor-powe-44e56cf7`; source: the helm's brief
  to finish the governor and power-cap work (the builder's branch was never pushed, so the door was built here).
- **2026-12-15** — a rework Eindri (`rework-1283-efa3e77`): the boot unit no longer runs or reads any user-writable file, and the
  note names no machine or CPU model; source: the judge's two items on PR #1283.
