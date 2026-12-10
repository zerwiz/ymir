# Runbook — factories and swarms: how many agents a task gets

Ymir scales in five levels. This page says how to raise each one, how a team is recorded, and how to choose.

| Level | What it is | Raise it with | Who coordinates |
|---|---|---|---|
| 1 · **helm** | the primary agent, doing it in hand | nothing to raise | the operator |
| 2 · **Eindri** | one worker, one errand, one worktree | `bin/agents/eindri-start.sh` | the helm |
| 3 · **team** | several workers on one goal, or several minds on one question | several `eindri-start.sh` runs and `bin/forge/gather.sh`; or the council | the helm, or the council's chair |
| 4 · **tiny factory** | a fixed chain of roles with typed hand-offs and gates | the Smíðja (`smidja`) | Völundr, the factory's lead |
| 5 · **fleet swarm** | work spread over several machines | `bin/fleet/fleet-tell.sh`, `bin/fleet/arm-send.sh` | each machine's arm holder |

## Choose the level

Take the lowest level that fits. Each step up costs context, memory and attention.

| The task | Level |
|---|---|
| a question, a lookup, a one-line check | 1 · helm. A short errand is done in hand |
| one change in one set of files, with a proof | 2 · Eindri |
| several changes that touch different files and ship together | 3 · team, gathered into one PR |
| a decision that is expensive to reverse | 3 · council |
| the same plan → build → review shape, run again and again | 4 · factory |
| work that needs another machine's hardware or checkout | 5 · fleet |

`bin/seat/herdr-run.sh worth-a-smith "<errand>"` answers whether something is an errand at all.

**One errand per set of files.** Two workers editing one file collide.

**No unbounded swarm.** The number of agents is limited by the machine's memory (plan 314). More agents is the wrong
answer to a slow machine.

## Level 1 — the helm

The primary plans, reviews and dispatches. A harness never spawns its own subagents (`RULES/49`); extra hands are
always Eindri.

## Level 2 — one Eindri

```bash
bin/agents/eindri-role.sh choose "<task text>"                      # which figure fits
bin/agents/eindri-start.sh "<errand>" --id <errand> --dry-run       # the seat plan, nothing seated
bin/agents/eindri-start.sh "<errand>" --id <errand> --project <path|id|alias> --kind <pi|opencode|claude> --model <model>
bin/agents/eindri-send.sh --from "agent <you>" <errand> "<line>"
```

`--id` names a real errand: a worktree, a recorded seat and a heartbeat. Without it the agent is only seated.

The lower door, `bin/agents/einherjar-spawn.sh <id> <project-dir> --mode <direct-PR|local-only|no-mistakes|batch>`,
also takes `--isolation` for untrusted code and `--dry-run`. Full road: [sending an Eindri](send-an-eindri.md).

## Level 3 — a team

### A batch of workers

Send several errands with the delivery mode `batch`. Each commits on its own `eindri/<id>` branch and does not push.
Then gather them:

```bash
bin/forge/gather.sh --list-finished
bin/forge/gather.sh <id> <id> --dry-run
bin/forge/gather.sh <id> <id>                 # one integration worktree, gates once, one PR
bin/forge/gather.sh --continue <batch>        # after you resolve a conflict it stopped on
```

### The council — several models, one question

Two to five models answer, debate and hand down one verdict that keeps the disagreements visible (plan 92).
The seats are listed in `$YMIR_HOME/config/logretta-stack.yaml`.

```bash
bin/pi/logretta-ensure.sh status                                  # is a council seated?
bin/pi/logretta-panes.sh up --room <room>                         # one pane per seat, so you can watch
bin/pi/logretta-council.sh divide --room <room> --task "…"        # the chair splits the task
bin/pi/logretta-council.sh sortie --room <room> --task "…"        # every seat on the same quest
bin/pi/logretta-panes.sh down
```

Inside a pi session the tools are `logretta_stack` and `logretta_sit`. See `docs/features/the-council-of-models.md`.

## Level 4 — the tiny factory

A factory is small teams of specialised agents, each with its own context, model, prompt and tools, run by one lead,
with human approval gates (plans 314 and 315).

The Smíðja lives in its own repository and installs into its own home:

```bash
bin/apps/apps.sh install smidja
bin/desktop/smidja-board.sh status       # its board, port 8437
```

`ymir smidja [build|start|stop|status]` is the same board door. The `smidja` command (`doctor`, `chains`, `run`,
`tail`, `decide`, `audit`) is documented in `docs/features/smidja-the-command-and-mcp.md`. It is available only after
the install; `scripts/smidja` prints that install line when it is missing. Those verbs were **not** run for this page.

A run can also start from the clock or an event:

```bash
bin/time/event-trigger.sh --list
bin/time/event-trigger.sh <event-name> --dry-run
bin/time/event-trigger.sh --install-cron --dry-run
```

The `trigger:` block lives in the smithy's own config. No block means manual.

Plan 315 records a herdr surface (each factory agent in its own pane), a team as a `stacks:` block, and a memory bound
that refuses a team too big for the machine. That code belongs to the Smíðja's repository. Check it there with
`smidja doctor` before you rely on it.

| Part of the factory | State |
|---|---|
| figures, per-agent models, a worktree per errand | built |
| the council | built |
| the Smíðja's chains, gates and trace | built, in its own repository |
| a team file per project that Ymir's dispatcher reads | **PLANNED** (plan 314) |
| a lead that tunes its own members | **PLANNED** (plan 315) |
| a per-team queue of asks with a state (open, answered, expired) | **PLANNED** (plan 314) |
| a written social contract per room | **PLANNED** (plan 314) |

## Level 5 — the fleet

Every machine has its own arm holder. Talk to it; do not type into its panes by hand.

```bash
bin/fleet/arm-send.sh --who                                    # who holds the arm, everywhere
bin/fleet/arm-send.sh <machine> "<one line>"                   # hand that holder a signed line
bin/fleet/fleet-tell.sh --to <machine> --dry-run "<line>"      # which road it would take
bin/fleet/fleet-tell.sh --to <machine> "<line>"
bin/fleet/fleet-tell.sh --steer  --to <machine>:<errand> "<line>"
bin/fleet/fleet-tell.sh --answer --to <machine>:<errand> "<answer>"
bin/fleet/fleet-tell.sh --stop   --to <machine>:<errand> "<why>"
bin/agents/tell.sh --list                                      # every reachable agent on this machine
```

Machine names come from the fleet registry in the operator's home. `bin/fleet/role.sh show` prints the roles.
A tell is **handed**, not done, until the receiver answers.

## How a team is recorded

There is **no single team object yet**. What is recorded today:

| Unit | Where it is written |
|---|---|
| one errand | `state/<id>.meta`, `state/<id>.status`, its report and handoff packet |
| a gathered batch | the one pull request's body lists every errand; each status gets `done: shipped in PR <url>` |
| a council | the stack file (who sits) and the room's record (what was said) |
| a factory run | the Smíðja's trace database in the home |

**PLANNED (plans 314 and 315):** one `team: <errand>` mark on every seat raised for one goal, so a team can be scored
as a team and not pane by pane.

## Related

- [the three loops](loops.md) · [agents and models](agents-and-models.md) · [a2a](a2a.md)
- `docs/features/gather-a-batch.md` · `docs/features/smidja-and-volundr.md`
- The private map of this fleet's agents and teams: `$YMIR_HOME/hodd/docs/architecture/`

## CHANGE LOG

- **2026-12-10** — written (errand `runbooks-loops-factories-uis`; plans 92, 314, 315). Usage read from each command's
  `--help`; the `smidja` verbs come from their feature page.
