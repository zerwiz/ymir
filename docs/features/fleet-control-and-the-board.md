# Fleet control and the board — no machine is killed by too many workers

Every machine in the fleet says how much room it has. A machine that is overloaded holds new workers and heavy jobs
and names a machine with room. Every agent claims its task before it starts and reports on it while it works, so
nobody takes the same task twice. And one line reaches every agent at once: stop, pause, resume or report.

Bilskirnir's **Fleet board** page shows all of it, on a desktop and on a phone.

## What it is for

On 2026-12-13 one machine reached load 72 on 16 cores at 99 °C with 27 agents, the heart ran with its swap 73 %
full, and two workers took the same task. Nothing counted Cloudroom threads, and no road refused a new worker.

## What you need

- the home on the machine (`$YMIR_HOME`), with the fleet registry `hodd/data/fleet.json`;
- for each machine on the board: a builder budget (`hosts.<host>.builders`) and a road (`user` and `tailnet`, or `ssh`);
- ssh from the machine that reads the fleet to each other machine (the same road `arm-send.sh` uses).

## The commands

| Command | What it does |
|---|---|
| `bin/fleet/room.sh` | this machine's room, measured now |
| `bin/fleet/room.sh --fleet` | every fleet machine's room; a machine that does not answer is named |
| `bin/fleet/room.sh board --json` | the board: every machine's room and every claim with its progress |
| `bin/fleet/governor.sh check [--heavy]` | may a worker (or a heavy job) start here? exit 0 yes, 3 no, 4 not measured |
| `bin/fleet/governor.sh start task:<slug> --task "<words>"` | the room check, then the claim: run it before you take work |
| `bin/agents/claim.sh report <key> --progress "<words>" --pct 40` | tell the board how far you are |
| `bin/agents/claim.sh report task:<slug> --pr <url> --done` | close a `task:` or `job:` key with its PR (a `pr:` key is judged again, so it stays open) |
| `bin/fleet/tell-all.sh --machine <host> pause` | pause every agent on one machine |
| `bin/fleet/tell-all.sh --dry-run report` | list every agent a line would reach, and send nothing |
| `bin/fleet/governor.sh log` | the governor's last holds on this machine |

## When a machine holds new work

The governor holds new workers when any one of these is true:

| Limit | Workers | Heavy jobs |
|---|---|---|
| 5-minute load per core | 1.25 | 1.00 |
| hottest CPU sensor | 90 °C | 88 °C |
| memory free | under 10 % | under 15 % |
| swap in use | 60 % | 75 % |
| workers (Cloudroom threads and Ymir workers) | the budget | not judged |

Set a machine's own limits in its registry row: `"governor": {"temp_c": 85, "load_per_core_heavy": 0.8}`.

- `eindri-start.sh` refuses to seat a worker on a holding machine (exit 3) and names a machine with room.
- `heavy-slot.sh` makes a heavy job wait for the machine to cool. After 15 minutes it runs anyway and says so.
- A Cloudroom thread runs `governor.sh start` itself; the fixed core every worker reads tells it to.
- `YMIR_GOVERNOR=off` skips the check for one command. The skip is printed and logged.

## The board in Bilskirnir

Open **Fleet board** in the sidebar, or go to `#fleet` on the hall's address. For each machine you see the
workers against the budget, the load, the heat, memory, swap, each GPU and the disk. A holding machine is red, with
its reasons. A silent machine is named. Below that is the work: each claimed task with its machine, its agent, its
progress, what it waits for and its PR. A claim with no heartbeat for 2 hours shows as gone quiet. Claims quiet for
over a day are counted, not listed.

**Talk to every agent** sends Report, Pause, Resume, Stop or your own line, to every agent or to every agent on one
machine. You see who it will reach first, and nothing is sent until the second tap. Every agent's result is shown.

## Limits

- The budgets recorded on 2026-12-13 are provisional (8, 4 and 4 on three machines). The Allfather sets the real ones.
- An agent is a running harness process. A Cloudroom thread whose process has stopped is not counted.
- Telling a Cloudroom thread needs `room-cli` on the machine that sends.

## CHANGE LOG

- **2026-12-13** — written with plan 419 parts 7 and 8, at the Allfather's word.
