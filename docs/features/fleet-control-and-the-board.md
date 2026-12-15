# Fleet control and the board — no machine is killed by too many workers

Every machine in the fleet says how much room it has. A machine that is overloaded holds new workers and heavy jobs
and names a machine with room, and pauses heavy work on a machine past its heat, load or memory line. Every agent claims its task before it starts and reports on it while it works, so
nobody takes the same task twice. And one line reaches every agent at once: stop, pause, resume or report.

Bilskirnir's **Fleet board** page shows all of it, on a desktop and on a phone.

## What it is for

On 2026-12-13 one machine reached load 72 on 16 cores at 99 °C with 27 agents, the heart ran with its swap 73 %
full, and two workers took the same task. Nothing counted Cloudroom threads, and no road refused a new worker.

## What you need

- the home on the machine (`$YMIR_HOME`), with the fleet registry `hodd/data/fleet.json`;
- for each machine on the board: a builder budget (`hosts.<host>.builders`, which puts it in the fleet and is shown, never a limit) and a road (`user` and `tailnet`, or `ssh`);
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
| `bin/fleet/governor.sh chill` | one pass on running work: pause or resume a heavy worker (the timer runs it each minute) |
| `bin/fleet/governor.sh chill thaw` | resume everything the governor paused |
| `bin/fleet/governor.sh log` | the governor's last holds and pauses on this machine |
| `bin/fleet/room.sh place` | every other machine with room, roomiest first: where a held errand goes |
| `bin/agents/eindri-place.sh take <errand>` | the arm holder's one command: seat an errand another machine placed here |
| `bin/agents/eindri-place.sh list` | the errands this machine placed elsewhere or took in, and where each went |
| `bin/seat/ssh-scope.sh install` | seat the ssh ceiling block in `~/.ssh/rc` on a declaring seat (no sudo) |

## When a machine holds new work

The verdict is measured headroom. How many workers run is shown on the board and never holds a machine.
The governor holds new work when any one of these is true:

| Reading | Light worker | Heavy job |
|---|---|---|
| free cores (cores minus the 5-minute load) | under 1 | under a quarter of the cores, at least 2 |
| hottest CPU sensor, mean of the last 60 s | 90 °C | 85 °C |
| hottest GPU | 87 °C | 83 °C |
| memory free | under 10 % | under 15 % |
| swap in use, with memory pressure (below) | 60 % | 60 % |
| freest GPU's memory | not judged | under 10 % free |

A full swap alone holds nothing: idle pages stay there long after their cause is gone. Swap counts only when it is
past its line and at least one of these is true: under 15 % of memory available, under 4 GB available, or 256 or
more pages a second moving to and from swap (about 1 MB a second on 4 KB pages). The registry names are
`swap_mem_avail_pct`, `swap_mem_avail_gb` and `swap_io_pages_s`.

A heavy job is a build, a test suite or a model load: `governor.sh check --heavy` or `start --heavy`.
Set a machine's own limits in its registry row: `"governor": {"temp_c": 85, "free_cores_heavy": 6}`.

- `eindri-start.sh` does not seat a worker on a holding machine. It places the errand on another machine by itself
  (see the next section). With `YMIR_PLACE=off` it refuses instead (exit 3) and names the machine with the most room.
- `heavy-slot.sh` makes a heavy job wait for the machine to cool. After 15 minutes it runs anyway and says so.
- A Cloudroom thread runs `governor.sh start` itself; the fixed core every worker reads tells it to.
- `YMIR_GOVERNOR=off` skips the check for one command. The skip is printed and logged.

## A held errand starts where there is room

When this machine holds, `eindri-start.sh` places the errand on the fleet machine with the most measured room. The
pane count and the worker count are never read.

1. **The machine is chosen by room.** The score is the machine's free cores, discounted when its free memory is low
   and when it runs near its heat line. Only machines that have room are offered (`room.sh place`).
2. **The brief goes over the fleet road.** It is written onto that machine's state shelf (`eindri-placed/<errand>.json`)
   with the caller's flags, the project's registry id and the original sender.
3. **That machine's arm holder seats it.** The arm holder is handed one command through `arm-send.sh`:
   `bash bin/agents/eindri-place.sh take <errand>`. The arm holder runs it with its own `eindri-start.sh`, inside its
   own herdr session. A plain `eindri-start.sh` over ssh cannot seat a worker.
4. **A refusal passes it on.** If the machine has no road, nobody holds its arm, or it holds new work itself by the
   time its arm holder runs `take`, the errand goes to the next machine with room. A machine already tried is never
   offered the errand again.
5. **With no room anywhere, the errand waits.** It prints one line, exits 3, and asks no arm. Nothing retries.
6. **Reports go back to the sender.** The original sender travels with the brief. The receiving machine records it,
   so `reply.sh` carries the worker's answers back to the sender's own machine. The sender is also told, in one line,
   where the errand was seated.

The placing machine records where the errand went in `eindri-placed/<errand>.meta` (`machine=`, `tried=`, `state=`).
`eindri-place.sh get <errand> machine` reads it.

A project that is not in the registry has no clone on another machine, so its errand is not placed. It is refused
as before.

## When a machine is strained, running work is paused

Every minute the `governor-chill` timer looks at the machine. It acts past any of these: CPU 90 °C, GPU 87 °C,
load 1.25 per core (5-minute and 1-minute both), under 10 % memory free, or swap under the same pressure rule
as above. Closing an errand drops it from the paused list and kills what was stopped, so it is never resumed.

- It pauses the youngest worker that is doing heavy work, one per pass. Heavy means a build-nice step, half a core
  or more, or 2 GB or more. The worker's own harness keeps running; everything below it is stopped (`SIGSTOP`).
- It resumes one worker per pass once the readings have fallen back by a margin, or after 15 minutes if heat and
  load are fine, even while memory stays low (memory is not freed by pausing); that worker is then left running for
  another 15 minutes unless heat or load return.
- It never pauses the arm holder's session, a person's own session, or anything it did not count as a worker.
  During a desk call it pauses nothing.
- A worker it cannot pause is named on the board as the one to hand over, and you are told.
- Every act is in `governor.sh log`, on the board (`paused,` and `hand-over,` lines) and in a notice to you.

## Work that arrives over ssh enters the ceiling

An `ssh` session on a seat that declares it (`$YMIR_HOME/config/machines/<host>/ssh-ceiling`) is adopted into the
build-nice scope before sshd starts the shell or remote command, so interactive work and `ssh host 'command'` inherit
the CPU/IO weight and nice level. `bin/seat/ssh-scope.sh exec -- <command...>` wraps a forced command; `install` seats
the `~/.ssh/rc` block once (mode 600, no sudo). `YMIR_SSH_CEILING=1` declares it for a single check.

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
- The Bilskirnir page does not draw the paused list yet; `room.sh board` and its JSON carry it.
- Stopped work in a container daemon (`docker build`) keeps running; only the worker's own processes stop.
- An agent is a running harness process. A Cloudroom thread whose process has stopped is not counted.
- Telling a Cloudroom thread needs `room-cli` on the machine that sends.
- A placed errand is handed to an arm holder, not yet seated. It is seated when that holder runs `take`. An arm holder
  that never answers leaves it handed, and the record says so.

## CHANGE LOG

- **2026-12-13** — written with plan 419 parts 7 and 8, at the Allfather's word.
- **2026-12-14** — kvasir (errand governor-adaptive-419), for the operator: the verdict is measured headroom and
  the worker count no longer holds; a heavy lane needs more; the governor now pauses and resumes running work. Source:
  the errand's brief and plan 419 part 7.
- **2026-12-14** — sindri (errand fix three fleet faults), for the operator: CPU heat is judged on the mean of the last
  60 s, not on one reading, so a turbo spike no longer holds an idle machine. Source: the problem register.
- **2026-12-14** — Hávi (errand fleet-placement), for the operator: a held errand is placed on the machine with the
  most measured room through its arm holder, passed on when a machine refuses, and waits in one line when the whole
  fleet holds; the new commands are added to the table. Source: the Allfather through Rödd, 2026-12-14, and plan 419
  part 7.
- **2026-12-15** — plan 448: ssh sessions and forced commands enter the build-nice ceiling on a declaring
  seat (`bin/seat/ssh-scope.sh`), so work over ssh is counted by the governor and paced by the ceiling. Source: the
  errand brief and plan 448.
