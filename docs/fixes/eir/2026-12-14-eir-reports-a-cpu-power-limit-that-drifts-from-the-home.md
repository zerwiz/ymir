# Eir reports a CPU power limit that drifts from the home

**Component:** eir · **Date:** 2026-12-14 · **By:** Eindri `sindri-finish-the-governor-powe-44e56cf7`

## What was wrong

Nothing watched a machine's CPU power limit. A reboot, a firmware update or another tool could put the package back at
85 W / 130 W, and the box would run hot until someone noticed the fans.

## What changed

`bin/agents/eir-doctor.sh` has a new surface, `powercap`, registered in `.agents/config/surfaces.yaml` (risk `never`,
every role). Its check is `bin/fleet/power-cap.sh drift`: healthy when the limits match the home's
`config/power-cap.yaml` for this machine, or when the home holds no value, the platform has no powercap, or no limit
is writable (an AMD kernel without one). When they differ, the row says which limit and by how much, and names the
door (`bin/fleet/power-cap.sh install`, which prints the one sudo line). Eir never runs it: setting the limit needs root.

## Proof

`bin/agents/tests/test_eir_register.sh`: 19 passed with the new row; `eir-doctor.sh check` prints
`"powercap","ok","the CPU power limit matches the home …"` on the machine where it was built; the drift reading itself is covered by
`bin/fleet/tests/test_power_cap.sh` (drift names both limits; silent after apply; silent with no road).

## CHANGE LOG

- **2026-12-14** — written by Eindri `sindri-finish-the-governor-powe-44e56cf7`; source: the helm's brief item 1 ("Eir's drift report").
- **2026-12-15** — a rework Eindri (`rework-1283-efa3e77`): the fix command is `install`, and the proof names no machine (the judge's items on PR #1283).
