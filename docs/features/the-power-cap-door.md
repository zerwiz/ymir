# The power-cap door

> **Status: built.** `bin/fleet/power-cap.sh`, tested against a fake sysfs root
> (`bin/fleet/tests/test_power_cap.sh`). Linux only; any other platform says so and exits 0.

## What it is

A laptop's CPU is allowed a power budget (PL1 for the long run, PL2 for a short burst). Some firmware leaves it far
above what the cooling can carry, and the machine then sits at 90 °C with the fans at the stop while the governor
holds work "for heat". The power-cap door reads that budget, sets the one **your home** chose for this machine, and
keeps it set at boot.

## What you need

- A Linux machine with Intel RAPL (`/sys/class/powercap`), or an AMD machine with `ryzenadj` installed.
- Your value in the home: `config/power-cap.yaml`, one line per machine. The public repository names no machine.

```yaml
hosts:
  my-laptop: { pl1_w: 35, pl2_w: 50 }
```

## Do it

```bash
bin/fleet/power-cap.sh status          # limits, live watts, temperature, the home's value
bin/fleet/power-cap.sh install         # prints the one sudo line that sets the limits now and at every boot
```

The line it prints carries your values inside a unit that root owns. At boot, root reads and runs nothing you can
write. After you change the value in the home, run `install` again and run the new line.

When a machine is hot, the governor says what the cap is, how many watts it draws, and whether the limit is above the
home's value, so the verdict reads "run `power-cap.sh install`" instead of only "hand over". Eir (`ymir_heal`) reports a
machine whose limits drift from the home, and names the door that prints the sudo line; she never runs it.

An AMD machine whose kernel exposes only an energy counter has nothing to set: the door says so and exits 0, and the
governor still reports the temperature.

## CHANGE LOG

- **2026-12-14** — written with the door (Eindri `sindri-finish-the-governor-powe-44e56cf7`, for the helm): status, apply, install, drift; the governor's heat note; Eir's `powercap` surface.
- **2026-12-15** — a rework Eindri (`rework-1283-efa3e77`): `install` is the one road to root, with the values baked into the unit; no machine named (the judge's items on PR #1283).
