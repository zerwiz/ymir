# The canary — every link of the fleet's road, proven every hour

## What it is

A small program that sends a dummy errand down the same roads real work takes, every hour, and says
which link broke. It also checks the services that must stay up: the arm, the well bridge, the record
doors and honcho.

## What you need

- Elixir on the seat: `bin/engine/prereq-ensure.sh elixir` (user-local, no sudo).
- `gh` signed in, a clone of the repository, and a running herdr.
- On a seat other than the heart: ssh to the heart, to write the result where Gimlé reads.

## Do it

Check the services only. It changes nothing:

```bash
bin/canary/canary.sh probes
```

Run one cycle without a pull request, with the alert in dry-run:

```bash
bin/canary/canary.sh once --no-deliver --quiet-alert
```

The hourly service is installed and started by the fleet step, on every seat that does work:

```bash
bin/fleet/fleet-ensure.sh ensure
```

Each run cleans up after itself. A run with a pull request files its request in the home first, as
any errand does.

## What you see

One line per link, then the verdict:

```
  ok       arm       held by pid …, session …, heartbeat 4s
  ok       bridge    the well bridge answers
  …
GREEN: no link is broken
```

Each row of the record carries `entry`, the ID of the feature it proves in `docs/features/_catalogue/entries/`;
`probes` prints it as the last column.

The same result is in `<state>/canary/latest.json`, and in `canary-<machine>.json` where Gimlé reads.
Its `needs_you` list is empty when all is well.

## What it costs

Each run seats one worker. Each run with a pull request also costs one review on the heart, and the
run waits up to 90 minutes for it.
The pull request half is **off by default** (`YMIR_CANARY_DELIVER_EVERY=0`): a run proves the probes and the worker
road only. Arm it on purpose once one live cycle has passed brief, review and merge: `YMIR_CANARY_DELIVER_EVERY=1` runs
it every hour, `6` every sixth hour.

## Settings

| Variable | Default |
|---|---|
| `YMIR_CANARY_REPO` | the Ymir repository |
| `YMIR_CANARY_BASE` | `canary/base` (never `main`) |
| `YMIR_CANARY_PROJECT` | `~/ymir` |
| `YMIR_CANARY_KIND` | `claude` |
| `YMIR_CANARY_DELIVER_EVERY` | `0` (the pull request half is off) |
| `YMIR_CANARY_GIMLE` | the heart's `gimle/desk/data` |
| `YMIR_CANARY_BRIDGE_URL`, `_DOORS_URL`, `_HONCHO_URL` | loopback; honcho on the heart |

## CHANGE LOG

- **2026-12-11** — the council-fix errand: every row names its catalogue entry (the ruling's item 5).

- **2026-12-10** — opened with the canary (plan 392). Same day, the heart's PR loop (forseti): the pull request half
  is off by default (`YMIR_CANARY_DELIVER_EVERY=0`) until a live cycle proves it, on the judge's item 2 for PR #1033.
