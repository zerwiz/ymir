# Runbook — the three loops: in, near and out

Ymir does work at three distances from the operator. This page says who acts in each, which commands they use, what
pulls a human back in, and how to move a class of task one step further out.

| Loop | The operator | The house | Example |
|---|---|---|---|
| **In** the loop | prompts, watches, answers each turn | one primary agent works in front of them | a question, a design talk, a fix made together |
| **Near** the loop | seals the result | workers build, a reviewer judges, then it waits for the seal | an errand that ends in a pull request |
| **Out** of the loop | reads a report, or hears nothing | timers run upkeep and speak only on a fault | the nightly update and heal |

Every command here runs from the repository root. Anything not built is marked **PLANNED** with its plan number. Plan
numbers refer to the plan ledger in the operator's private home.

## In the loop — the operator prompts

**Who acts:** the operator and the primary agent of the seat. The primary holds *the arm*: the session lock, the wake
queue, dispatch and the answers. One session on each machine holds it.

| Step | Command |
|---|---|
| Start a session (once; the harness may inject it for you) | `bin/time/saga-session-start.sh` |
| Read one part of the digest | `bin/time/saga-session-start.sh --section <name>` (`--list` names them) |
| Who holds the arm here | `bin/voice/rodd-arm.sh who` |
| Who holds it on every machine | `bin/fleet/arm-send.sh --who` |
| Ask several models one question | the council: see [factories and swarms](factories-and-swarms.md#the-council--several-models-one-question) |

**What triggers a human:** every turn. That is the cost of this loop.

**Move a task class out (in → near):** when you have prompted the same kind of work twice, write it as a brief with a
*Task* and a *Delivery contract* section and send a worker:

```bash
bin/agents/eindri-start.sh "<the errand>" --project <path|id|alias> --id <errand> --dry-run
bin/agents/eindri-start.sh "<the errand>" --project <path|id|alias> --id <errand>
```

The move is complete when the brief names a proof the worker can run itself. See
[sending an Eindri](send-an-eindri.md).

## Near the loop — the fleet works, then waits for the seal

**Who acts:** the primary (briefs and checks), the worker (builds), the reviewer (judges), the operator (seals, or has
granted the seal in advance).

```mermaid
flowchart LR
  brief[brief] --> worker[worker in its own worktree]
  worker -->|branch + handoff packet| shelf[review shelf]
  worker -->|reply / wake| arm[arm holder]
  shelf --> judge[reviewer]
  judge -->|verdict| gate{who merges?<br/>the project's delivery row}
  gate -->|operator-merges| op[the operator seals]
  gate -->|reviewer-merges| ship[the reviewer's merge door]
```

### The doors, in order

| # | Who | Door | What it does |
|---|---|---|---|
| 1 | primary | `bin/agents/eindri-start.sh "<errand>" --id <errand>` | worktree, pane, record, and the Bearings section on the brief |
| 2 | primary | `bin/agents/eindri-send.sh --from "<who>" <pane\|errand> "<line>"` | one stamped line into the worker; refuses a pane whose input box holds text |
| 3 | worker | `bin/agents/reply.sh --ask --errand <id> "<question>"` | files a question and sends it to whoever sent the errand |
| 4 | worker | `python3 bin/forge/handoff-packet.py write <id> --task … --plan … --gate "name\|cmd\|exit\|tail" --test "cmd\|exit\|tail" --record "path\|what"` | writes the handoff packet; `check <id>` verifies it |
| 5 | worker | `bin/agents/reply.sh --errand <id> "<verdict and findings>"` | the result, as a message, to the sender |
| 6 | worker | `bin/agents/eindri-acclaim.sh <id> --terminal done\|failed\|needs-decision` | the terminal act: closes the errand's record |
| 7 | primary | `bin/agents/veil.sh received <id>`, then `accepted <id>` or `rework <id> "<why>"` | says the report arrived and whether the build is right |
| 8 | shelf | `bin/forge/review-shelf.sh list` / `take <id>` / `tick` | what waits for review, and how long |
| 9 | trigger | `bin/forge/review-watch.sh --status` / `--judge <n>` | finds open PRs with no verdict and seats the judge |
| 10 | reviewer | `bin/forge/review-seat.sh status` / `ensure` | keeps a reviewer seated |
| 11 | reviewer | `bin/forge/review-verdict.sh write <pr> --head <sha> --verdict PASS\|REFUSE\|NEEDS-REWORK --reason "<line>"` | the judge's one act of writing |
| 12 | merge | `bin/forge/ship.sh --check <pr>`, then `bin/forge/ship.sh <pr>` | merges only when all six conditions hold, including `delivery: reviewer-merges` |

Two more merge roads exist, both inside `bin/agents/pr-seal.sh`: `seal` (the judge's road, used by
`bin/forge/judge-merge.sh act <review-id>`) and `own` (a worker merges its own clean PR, only where its brief says so
and the project registry grants it). Read each script's header before using it. The law is `RULES/08`.

**The brake:** a file named `.seal-hold` in the state directory stops every merge. A `hold` label or a draft stops one
pull request.

### What triggers a human

| Trigger | How it reaches them |
|---|---|
| a worker's question | `reply.sh --ask`; unanswered questions wake the primary, then the operator |
| a report nobody received | `veil.sh sweep` resends it after 2 minutes and marks it red after 10 |
| a pull request under `operator-merges` | `pr-watch` tells the operator; they merge |
| a frozen worker | `eindri-stall.sh` wakes the primary, steers the worker, then messages the operator |

### Move a task class out (near → out)

1. The class has passed review several times without rework.
2. Its proof is a command with an exit code, not a person looking.
3. Set the project's row in the project registry to `delivery: reviewer-merges`. The merge no longer waits for a hand.
   This is the operator's own act.
4. Give it a trigger that is not a keystroke: a schedule row (below) or an event for the smithy
   (`bin/time/event-trigger.sh`).

## Out of the loop — upkeep on a timer

**Who acts:** timers and the schedule. A clean run is silent.

### Nornir, the schedule

Rows live in the operator's own `$YMIR_HOME/config/cron.yaml`. The repository ships only the shape,
`config/cron.yaml.example`. A row is `[@role] <when> <command>`.

```bash
bin/time/nornir-cron-start.sh            # keep one scheduler alive
bin/time/nornir-cron-start.sh --status   # is it live, how many rows, any invalid
bin/time/nornir-status.sh                # every job, judged on the seat that owns it
```

### The keepers

| Keeper | What it does | Door | Runs from (shipped shape) | Speaks when |
|---|---|---|---|---|
| **Gróa**, the updater | fast-forwards only, then mends forward | `bin/agents/groa-update.sh --check`, then without `--check` | nightly timer and a cron row | exit 4: a surface is owed; exit 1: the seat could not be seated |
| **Eir**, the healer | checks every surface in `config/surfaces.yaml`; mends | `bin/agents/eir-doctor.sh check`, `fix --safe`, `fix <surface>` | after Gróa each night; a daily cron row | a surface needs the operator's word (`ask`) or is report-only (`never`) |
| **Garmr**, the hound | watches listeners, egress and audit; read-only | `bin/ward/garmr.sh status`, `tail`, `verify` | its own units (`install` needs root) | a finding above its floor |
| **liveness sweep** | is an agent still in the pane? | `bin/agents/eindri-liveness.sh check`, `sweep` | every 5 minutes | a dead seat |
| **stall test** | is the work still moving? | `bin/agents/eindri-stall.sh check`, `sweep` | every 10 minutes | 20 minutes with no change, or one command past its limit |
| **session scanner** | reads every agent session on this machine | `bin/records/sessions.sh scan`, then `decisions`, `updates`, `alerts` | by hand | it does not speak; you read it |

**PLANNED (plan 368):** the scanner as a standing job on every seat, writing one table to the fleet's heart, with the
worst failure classes filed as tickets each night. The command is built; the shipped schedule has no row for it.

**PLANNED (plan 304):** run caps and cost caps on loops, a no-progress detector, and an idempotency key on every
side-effecting step.

### What triggers a human

An owed surface, a red guardian finding, a stalled worker nobody unstuck, or a failed night. To send a line yourself:

```bash
bin/notify/send.sh --source cron --severity MEDIUM --message "<one line>" --dry-run
```

### Add a job to the outer loop

1. Write the job as a command that ships in the repository and exits non-zero on a fault.
2. Make it silent when there is nothing to say, and bounded in time.
3. Add one row to `$YMIR_HOME/config/cron.yaml` with a role gate (`@heart`, `@forge`, `@dev`, `@hand`). An ungated
   row runs on every seat.
4. Check it: `bin/time/nornir-cron-start.sh --status` shows `invalid=0`.

## Which loop is a task in?

Ask in this order. Stop at the first *no*.

| Question | If no |
|---|---|
| Can the done condition be written down? | stay **in** the loop |
| Can a command prove it? | stay **near**, with the operator sealing |
| Is a wrong result cheap to undo, and can the run stop itself? | stay **near** |
| All yes | it can go **out** |

## Related

- [factories and swarms](factories-and-swarms.md) · [agents and models](agents-and-models.md) · [the UIs](uis.md)
- [deliver across the fleet](deliver-across-the-fleet.md) · [gates and wards](gates-and-wards.md)
- `docs/features/nornir-the-schedule.md` · `docs/features/groa-and-eir-update-and-heal.md` ·
  `docs/features/sessions.md`
- The private maps of this fleet: `$YMIR_HOME/hodd/docs/architecture/`

## CHANGE LOG

- **2026-12-10** — written (errand `runbooks-loops-factories-uis`; plans 304 and 368). Usage read from each command's
  `--help`; `pr-seal.sh` and `judge-merge.sh` read from their source headers.
