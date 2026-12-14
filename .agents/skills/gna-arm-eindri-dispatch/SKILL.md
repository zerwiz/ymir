---
name: gna-arm-eindri-dispatch
description: "How the helm, the arm holders and Eindri work together, fleet wide, and how Cloudroom threads send their own workers: who holds the arm and how to ask, what a non-holder may do, dispatch an Eindri (Ymir's herdr road) or a Cloudroom child thread (room-cli thread spawn), steer and hear back, avoid a double dispatch, and what to do when room-cli cannot reach Cloudroom. Use for arm, helm, eindri, cloudroom, dispatch, worker, errand, steer, tell."
---

# Gná — the helm, the arm and Eindri, fleet wide, and Cloudroom's own workers

Use this skill when you must get work done by a worker and are not sure which road is yours. There are two roads,
and the seat you sit in decides which one:

| You are | Your worker is | You send it with |
|---|---|---|
| a **Ymir session**: the helm, a pi session, a Ymir worker in a herdr pane | an **Eindri**, in a herdr tab or pane on its own worktree | `bin/agents/eindri-start.sh` |
| a **Cloudroom thread** (Local on any machine, or Cloud) | a **Cloudroom child thread** | `room-cli thread spawn --parent-self` |

Herdr panes and `eindri-start.sh` are Ymir's own road. A Cloudroom thread does not seat herdr panes. The law behind
the Ymir road is the contract topic `workers-and-dispatch.md` and `RULES/49-workers-are-eindri.md`.

Run Ymir commands from the pin (`~/ymir-runtime`), or from a Ymir checkout when the pin is absent.

## The parts

| Part | What it is | Where it lives |
|---|---|---|
| **The arm** (Gná) | One Ymir session on each machine holds it. It drains the wake queue, dispatches errands, answers reports. | A lease file, `<state>/.arm.lease`, with a heartbeat. |
| **The helm** | The session that holds the arm on a machine. It plans and steers; workers do the building. | A herdr pane on that machine. |
| **Eindri** | Ymir's workers. Each one sits on its own Yggdrasil worktree, in its own herdr tab or pane, with a recorded sender. | `<state>/<errand>.meta`, `<state>/eindri-briefs/`. |
| **Cloudroom threads** | Agent threads run by the Cloudroom server, Local on a fleet machine or Cloud on Cloudroom's VM. Their children are Cloudroom threads too. | `room-cli thread list`, `room-cli thread show <id>`. |

A message from an agent or a script is never the operator. Only a line stamped as his own (his voice, his terminal,
his Telegram, his click) is him.

## 1. Who holds the arm, and how to ask

```bash
bin/voice/rodd-arm.sh who          # this machine: holder pid, generation, role, heartbeat age
bin/fleet/arm-send.sh --who        # every machine in the fleet registry
```

- The lease is the authority, never a path. A missing, dead or stale lease (heartbeat older than 60 seconds) means
  **no arm is held**: `who` and `tell` exit 3.
- `rodd-arm.sh hold` takes a **vacant** arm only. It never steals a live one. A worker never takes the helm.

## 2. What a non-holder may and may not do

A Ymir session that does not hold the arm is **read-only for spawn, steer, merge and drain**. It says so instead of
acting.

| A non-holder may | A non-holder may not |
|---|---|
| read anything: `who`, `herdr agent list`, `herdr agent read <pane>`, the errand records | dispatch an Eindri on its own word |
| hand the holder a line: `rodd-arm.sh tell` or `fleet-tell.sh` | steer, stop or answer another worker |
| answer its own sender: `reply.sh` | drain or acknowledge the wake queue |
| report its own errand's result | merge, or take a held arm |

One exception: when the operator, in his own stamped word, tells a Ymir session to dispatch, it may. It then tells
the holder what it sent, as a record (section 5).

A Cloudroom thread is not a Ymir seat. It holds no arm and seats no Eindri. It sends its own children (section 7).

## 3. Hand the holder a line

On the same machine:

```bash
bin/voice/rodd-arm.sh tell --from "<who you are>" "<one line: what, where, proof>"
```

On another machine, or to every machine:

```bash
bin/fleet/arm-send.sh <machine> "<one line>"           # that machine's holder, over its ssh road
bin/fleet/fleet-tell.sh --to <machine> "<one line>"    # the one road for any target (also --all)
```

- A tell is **handed, not done**, until the holder answers. Read the answer with `bin/voice/rodd-arm.sh hear`.
- Never type a report into the helm's pane. Its input box is often in use, and a typed line reaches nobody until
  it is cleared. The wake queue is the road.

## 4. Dispatch an Eindri (Ymir sessions)

The holder, or a Ymir session the operator told to dispatch, runs:

```bash
bin/agents/eindri-start.sh "<the brief>" --role <role> [--project <id|path>] [--kind pi|claude|opencode] \
  [--pr <owner/repo#n>] [--plan <n.step>] [--sender "<who is answered>"]
```

- `--project` seats the worker in **that** project's clone, on a worktree of **that** repository.
- `--pr` and `--plan` take a claim in the fleet's claims ledger (`bin/agents/claim.sh`). A second dispatch for the
  same key is refused and names the holder. Use them whenever the errand is a PR or a plan step.
- `--sender` names who the worker answers when that is not the dispatching session (a dispatch carried in from
  another machine).
- The engine refuses a seat when no arm is held ("no helm, no errand"). `YMIR_DISPATCH_NO_HELM=1` overrides it, and
  the override is recorded in the errand's meta. Use it only at the operator's word.
- `eindri-start.sh` seats into herdr from inside a herdr pane, and also from outside one whenever a herdr server
  answers (`bin/seat/herdr-run.sh` `can_seat_eindri`, `YMIR_HERDR_OUTSIDE` default 1, since #1150). It refuses only
  when no herdr server answers, herdr is absent, or `YMIR_HERDR_OUTSIDE=0` / `YMIR_HERDR_PANES=0` is set; that
  refusal names its reason and is correct.
- `bin/agents/eindri-start.sh "<brief>" --project <p> --dry-run` prints the seat plan and seats nothing.

## 5. Never dispatch twice

Measured on 2026-12-13: a Cloudroom thread told the Ymir helm about a set of faults **and** set a worker on them.
The helm read the tell as a request and dispatched its own Eindri. Two workers then worked the same faults, and one
had to be stood down.

**One errand has one dispatcher, on one road.** Choose before you act:

1. **Hand it over.** Tell the holder the whole errand and send no worker yourself:
   `rodd-arm.sh tell --from "<you>" "dispatch request: <brief>"`. The holder dispatches it.
2. **Send it yourself** (your own Cloudroom child, or an Eindri if you are the holder). Then, if the helm must know,
   tell it **after** the worker is up, as a record that asks for nothing:
   `rodd-arm.sh tell --from "<you>" "working: <thread or errand id> on <faults> — record only, do not dispatch"`.

Before either, look for a worker already on it:

```bash
herdr agent list                                          # Ymir's panes and their agents, this machine
bash bin/time/saga-session-start.sh --section agents      # Ymir's live errands, from their records
bin/agents/claim.sh list --fleet                          # every claim on every seat
timeout 30 room-cli thread list --status active           # Cloudroom's working threads
```

Put the thread or errand id in every tell. A holder that sees "record only" looks before it dispatches.

## 6. Steer an Eindri, and hear back

```bash
bin/agents/eindri-send.sh --from "<you>" <pane|errand> "<one line>"      # a brief or a steer, this machine
bin/fleet/fleet-tell.sh --steer  --to <machine>:<errand> "<one line>"    # any machine
bin/fleet/fleet-tell.sh --answer --to <errand> "<the answer to its question>"
bin/fleet/fleet-tell.sh --stop   --to <errand> "<why>"                    # stop at a safe point
bin/agents/veil.sh steer --to <pane|errand> "<line>"                      # a steer with an id the worker receipts
```

- `eindri-send.sh` reads the worker's input box first. It refuses a box that holds text and never clears it, because
  the words may be the operator's.
- A send is not a landing. The door waits and checks the agent, its screen and its box before it reports.
- Read a worker: `herdr agent read <pane>`.

A worker answers its sender by itself:

```bash
bin/agents/reply.sh --errand <id> "<done|failed>: <verdict> — <findings> — <PR>"
bin/agents/reply.sh --ask --errand <id> "<one question, plain in its first line>"
```

In Claude Code and pi, the turn-end hook sends the final answer too. The report file
(`<state>/eindri-reports/<id>.md`) is the full record, never the only channel. A done needs evidence; the holder
answers each report with `bin/agents/veil.sh received <id>`, then `accepted` or `rework`.

## 7. From a Cloudroom thread: the worker is a Cloudroom thread

A Cloudroom thread sends work to a **child thread**. It does not seat herdr panes and does not run
`eindri-start.sh`. Those belong to Ymir sessions.

### Send a child

```bash
room-cli status --json                                      # check the server and this thread first
room-cli thread spawn --parent-self --prompt-file brief.md  # a child on this thread's machine
room-cli thread spawn --parent-self --project <project> --machine <machine> --new-environment worktree \
  --provider <claude-code|codex|pi> --model <model> --request-id <unique id> --prompt-file brief.md
```

- `--machine` sends the child to another computer that Cloudroom has connected. The project must have a folder on
  that machine (`room-cli project list`, `room-cli machine list`).
- `--new-environment worktree` gives the child its own git worktree, so it never collides with other work.
- `--request-id` makes a retry safe. Reuse the same id after an unconfirmed start; a new id makes a second thread.
- See which agents a machine has before choosing: `room-cli machine provider-cli status <machine> --json`.
- A Cloud child (`--machine cloud`) starts from GitHub: push first and pass `--base-branch <branch>`.

### Steer a child, and hear back

```bash
room-cli thread tell <child> "<one line>"        # Local: steers the running turn; Cloud: queues
room-cli thread show <child>                     # status: active means it is still working
room-cli thread output <child>                   # its last reply
room-cli thread log <child>                      # what it did
room-cli thread stop <child>
room-cli thread archive <child>                  # when its work is taken
```

End your turn to wait: Cloudroom wakes the parent when a child finishes. A child answers its parent with
`room-cli thread tell --parent "<result>"`. Unchanged output is no reason to resend; an active child may still get
the message.

### Telling the Ymir helm

A Local thread runs in a shell on a fleet machine, so it may hand that machine's Ymir holder a line with
`bin/voice/rodd-arm.sh tell`, or another machine's with `bin/fleet/arm-send.sh`. Keep section 5: either the
thread's own child does the work and the tell says "record only, do not dispatch", or the tell is a dispatch request
and the thread sends no child.

A Cloud thread runs on Cloudroom's VM. It has no Ymir pin and no road to the fleet's arm holders. Its road is its
parent: `room-cli thread tell --parent "<line>"`.

### When room-cli cannot reach Cloudroom

`room-cli` talks to the Cloudroom server. When the relay between the server and a machine drops, its commands hang
until they time out. Measured on 2026-12-13.

- Bound every call: `timeout 30 room-cli status --json`. If it times out, Cloudroom is unreachable. Do not loop.
- Check the machines once: `timeout 30 room-cli machine list`. A thread cut off from its host daemon is retried with
  `room-cli thread retry <thread>`; its worktree keeps what it wrote.
- Retry an unconfirmed spawn only with the **same** `--request-id`.
- **Say so.** Answer whoever asked for the work in plain words: the child was not started, the command, the error,
  and when you will try again. Never claim a worker that was not started.
- **Never fall back to herdr silently.** Do not run `eindri-start.sh` or seat a herdr pane in Cloudroom's place.
  If the work cannot wait, a Local thread may hand the Ymir holder an open request that says why:
  `rodd-arm.sh tell --from "cloudroom thread <id>" "Cloudroom unreachable (<error>) — dispatch request: <brief>"`.
  The holder decides; the thread sends nothing more for that errand, and says so to whoever asked.
- If the same call fails twice, stop and write down what blocked you.

## 8. Across machines

- Every machine has its own Ymir arm holder. `bin/fleet/arm-send.sh --who` lists them.
- The roads come from the fleet registry in the home (`hodd/data/fleet.json`): a user and a tailnet name for each
  machine. `arm-send.sh` and `fleet-tell.sh` use them over ssh, under a timeout. A machine with no road in the
  registry is reported, never guessed.
- An Eindri for another machine is dispatched **on** that machine, by its holder: hand the errand to that holder.
  The line carries the sender, so the worker answers across the fleet.
- A Cloudroom thread reaches another machine with `room-cli thread spawn --machine <machine>`, not over Ymir's roads.
- `fleet-tell.sh` reports one row per target. `arm=handed` means the wire took it. `typed=yes` means it fell back to
  the agent's pane. When a machine's arm is not held, the sender's own queue gets a wake saying so.

## Quick map

| I want to | Command |
|---|---|
| know who holds the arm here | `bin/voice/rodd-arm.sh who` |
| know who holds it everywhere | `bin/fleet/arm-send.sh --who` |
| ask the holder here to do something | `bin/voice/rodd-arm.sh tell --from "<me>" "<line>"` |
| ask another machine's holder | `bin/fleet/arm-send.sh <machine> "<line>"` |
| send an Eindri (Ymir holder only) | `bin/agents/eindri-start.sh "<brief>" --role <r> --project <p>` |
| send a worker from a Cloudroom thread | `room-cli thread spawn --parent-self [--machine <m> --new-environment worktree] …` |
| make sure nobody else is on it | `herdr agent list` · `bin/agents/claim.sh list --fleet` · `room-cli thread list --status active` |
| steer an Eindri | `bin/agents/eindri-send.sh --from "<me>" <pane> "<line>"` |
| steer one on another machine | `bin/fleet/fleet-tell.sh --steer --to <machine>:<errand> "<line>"` |
| steer a Cloudroom child | `room-cli thread tell <child> "<line>"` |
| answer my sender (Eindri) | `bin/agents/reply.sh --errand <id> "<result>"` |
| answer my parent (Cloudroom) | `room-cli thread tell --parent "<line>"` |

## CHANGE LOG

- **2026-12-13** — written by an Eindri (errand skill-helm-arm-eindri-cloudroom), at the operator's word: *"We need a
  skill for how the helm and Ymir works with arm holders and Eindri in Cloudroom, fleet wide."* Built from the
  contract topic `workers-and-dispatch.md`, `rodd-arm.sh`, `arm-send.sh`, `fleet-tell.sh`, `eindri-start.sh`,
  `herdr-run.sh`, `eindri-send.sh`, `reply.sh`, the home's machines-and-Cloudroom runbook and the Cloudroom
  `room-cli` skill. Carries two lessons measured that day: the double dispatch, and room-cli timing out when the
  relay drops.
- **2026-12-13** — corrected before merge, at the operator's word (*"Cloudroom doesn't need to send agents in herdr.
  That's a Ymir thing."*), carried by the helm: a Cloudroom thread's worker is a Cloudroom child thread
  (`room-cli thread spawn`); herdr and `eindri-start.sh` are Ymir's road only. Was: a section teaching Cloudroom
  threads to run `eindri-start.sh`, with a gate change to let them. That change was dropped. Added: what a thread does
  when room-cli cannot reach Cloudroom (say so; never fall back to herdr silently).
- **2026-12-14** — the counsellor seat (the arm holder), from the judge's item 2 on #1161: section 4 described the herdr gate as it stood before #1150 (a refusal outside a pane); it now states the gate on main — outside a pane it seats whenever a herdr server answers, and refuses only with a named reason. Fix note: `docs/fixes/agents/2026-12-14-the-gna-skill-states-the-herdr-gate-as-it-is.md`.
