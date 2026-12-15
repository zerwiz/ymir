# The CPU power cap is a house door, and a hot machine's verdict names it

**Component:** fleet · **Date:** 2026-12-14 · **By:** Eindri `sindri-finish-the-governor-powe-44e56cf7`, for the helm

## What was wrong

A laptop part whose firmware leaves its package limit at 85 W (PL1) and 130 W (PL2) runs at 88 to 100 °C with the fans
near their stop. On one machine (a laptop CPU, 35 to 45 W by design) that held, paused and asked to hand over work again
and again, and the governor's reason was only "CPU at 91 °C (limit 90 °C)". The cause was the cap, which the governor
never read. The fix on the day was a hand-made system unit (35 W / 50 W, the package fell from 87 °C to 77 °C in a
minute at the same load); nothing in the house owned it, and nothing watched it drift.

## What changed

- **`bin/fleet/power-cap.sh`** is the door. `status` prints the package's PL1 and PL2, the live watts (two `energy_uj`
  readings over a short window), the temperature and the home's value for this machine. `apply` writes the home's
  limits (root only; without root it exits 3 and prints the one sudo command). `install` prints the one sudo command
  that seats a boot unit running `apply`; it stores no password. `drift` exits 1 and says what differs.
- **The value is in the home**, `config/power-cap.yaml` (host → `pl1_w`, `pl2_w`, in either yaml form). Nothing in the
  public repository names a machine.
- **AMD.** An AMD kernel exposes `amd-rapl` zones with an energy counter and, today, no limit file; ryzenadj is the
  road when it is installed (`--stapm-limit`, `--slow-limit`, `--fast-limit`, in milliwatts). Where no writable limit
  exists, `status` and `apply` say so plainly and exit 0 (no ryzenadj probe is made as a writer, only `command -v`),
  and the governor still reports the temperature.
- **The MMIO view of the package is never the road.** `intel-rapl-mmio:0` is a second window on the same part (48 W /
  130 W on that machine) with no readable counter. It sorts before `intel-rapl:0` in some locales; the door and
  `room_measure.py` both skip it.
- **The governor reads the cap.** `room_measure.py` reports `power_cap` (`pl1_w`, `pl2_w`, live `watts`; null when the
  machine has no powercap zone). `room.py` ends a CPU heat reason, for a hold and for running work, with the cap, the
  live watts and the home's value, and says whether the limit is above it (run the door) or already the home's value
  (the heat is the load). A machine from an older release reports no cap and keeps the old reason.

## Retiring the interim unit

the machine's interim `/etc/systemd/system/ymir-power-cap.service` (35 / 50 W) stays until the door's own unit is seated.
The door's unit carries the same name, so the one line `bin/fleet/power-cap.sh install` prints replaces the interim
unit in place (it then runs `power-cap.sh apply` from the pin and reads 35 / 50 W from the home). Nothing is left to
disable. The operator confirms with `bin/fleet/power-cap.sh status`, then notes it in the machine's `~/CHANGELOG.md`.

## Proof

`bin/fleet/tests/test_power_cap.sh` (fake sysfs root: Intel limits and live watts, both yaml forms, apply, dry-run,
drift, unwritable → exit 3, AMD with no limit file → exit 0, the ryzenadj road, the MMIO zone skipped, install, unit):
24 passed. `bin/fleet/tests/test_governor_cap_note.py` (the note above the home's value, at it, with no home value,
with no writable limit, from an older release, in the running-work reason, and the real measurement against a fake
sysfs): 10 passed. `bin/fleet/tests/test_room_governor.sh`: 53 passed. On that machine, `room_measure.py` reports
`{"pl1_w": 35.0, "pl2_w": 50.0, "watts": 35.0}`.

## CHANGE LOG

- **2026-12-14** — written by Eindri `sindri-finish-the-governor-powe-44e56cf7`; source: the helm's brief
  "finish the governor and power-cap work on the machine" (the builder's branch was never pushed, so the door was built here).
