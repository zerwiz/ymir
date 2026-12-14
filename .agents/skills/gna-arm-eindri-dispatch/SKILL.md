---
name: gna-arm-eindri-dispatch
description: "How the helm, the arm holders and Eindri work together, fleet wide and from Cloudroom: who holds the arm and how to ask, what a non-holder may do, how a Cloudroom thread (Local, another machine or Cloud) reaches the helm and has an Eindri dispatched, how to steer and hear back, and how to avoid a double dispatch. Use for arm, helm, eindri, cloudroom, dispatch, worker, errand, steer, tell."
---

# Gná — the helm, the arm and Eindri, from any seat and from Cloudroom

Use this skill when you must get work done by a worker and you are not sure who may send it: from a herdr pane, from
a Cloudroom thread, from a unit or a cron, on this machine or another. It names the real commands. The law behind
it is the contract topic `workers-and-dispatch.md` and `RULES/49-workers-are-eindri.md`.

Run every command from the pin (`~/ymir-runtime`), or from a Ymir checkout when the pin is absent.

## The three parts

| Part | What it is | Where it lives |
|---|---|---|
| **The arm** (Gná) | One session on each machine holds it. It drains the wake queue, dispatches errands, answers reports. | A lease file, `<state>/.arm.lease`, with a heartbeat. |
| **The helm** | The session that holds the arm on a machine. It plans and steers; workers do the building. | A herdr pane on that machine. |
| **Eindri** | Workers. Each one sits on its own Yggdrasil worktree, in its own herdr tab or pane, with a recorded sender. | `<state>/<errand>.meta`, `<state>/eindri-briefs/`. |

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

A session that does not hold the arm is **read-only for spawn, steer, merge and drain**. It says so instead of
acting.

| A non-holder may | A non-holder may not |
|---|---|
| read anything: `who`, `herdr agent list`, `herdr agent read <pane>`, the errand records | dispatch an Eindri on its own word |
| hand the holder a line: `rodd-arm.sh tell` or `fleet-tell.sh` | steer, stop or answer another worker |
| answer its own sender: `reply.sh` | drain or acknowledge the wake queue |
| report its own errand's result | merge, or take a held arm |

There is one exception. When the operator, in his own stamped word, tells a session to dispatch, that session may
dispatch. It then tells the holder what it sent, as a record (section 5).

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

## 4. Dispatch an Eindri

The holder, or a session the operator told to dispatch, runs:

```bash
bin/agents/eindri-start.sh "<the brief>" --role <role> [--project <id|path>] [--kind pi|claude|opencode] \
  [--pr <owner/repo#n>] [--plan <n.step>] [--sender "<who is answered>"]
```

- `--project` seats the worker in **that** project's clone, on a worktree of **that** repository.
- `--pr` and `--plan` take a claim in the fleet's claims ledger (`bin/agents/claim.sh`). A second dispatch for the
  same key is refused and names the holder. Use them whenever the errand is a PR or a plan step.
- `--sender` names who the worker answers when that is not the dispatching session (a dispatch carried in from a
  Cloudroom thread or another machine).
- The engine refuses a seat when no arm is held ("no helm, no errand"). `YMIR_DISPATCH_NO_HELM=1` overrides it, and
  the override is recorded in the errand's meta. Use it only at the operator's word.
- `bin/agents/eindri-start.sh "<brief>" --project <p> --dry-run` prints the seat plan and seats nothing.

## 5. Never dispatch twice

Measured on 2026-12-13: a Cloudroom thread both told the helm about a set of faults **and** dispatched a worker for
them. The helm read the tell as a request and dispatched its own. Two workers then worked the same faults, and one
had to be stood down.

**One errand has one dispatcher.** Choose before you act:

1. **Hand it over** (the default for a non-holder). Tell the holder the whole errand and dispatch nothing:
   `rodd-arm.sh tell --from "<you>" "dispatch request: <brief>"`. The holder dispatches it.
2. **Dispatch it yourself** (only the holder, or a session the operator told to). Then tell the holder **after** the
   seat is up, as a record that asks for nothing:
   `rodd-arm.sh tell --from "<you>" "dispatched <errand> in pane <pane> for <faults> — record only, do not dispatch"`.

Before either, look for a worker already on it:

```bash
herdr agent list                               # the panes and their agents, this machine
bash bin/time/saga-session-start.sh --section agents    # the live errands, from their records
bin/agents/claim.sh list --fleet               # every claim on every seat
```

When a tell and a dispatch must both happen, put the errand id in the tell. A holder that sees "dispatched <id>"
looks before it dispatches.

## 6. Steer a worker, and hear back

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

## 7. From Cloudroom

Cloudroom runs agent threads on the fleet's machines from one server. A **Local** thread runs in a shell on one
machine (its worker program, the host daemon). A **Cloud** thread runs on Cloudroom's own VM.

### A Local thread, on any machine

A Local thread is a non-holder on the machine it runs on. It has a shell there, so Ymir's doors work:

```bash
bin/voice/rodd-arm.sh who                                   # is an arm held on this machine?
bin/voice/rodd-arm.sh tell --from "cloudroom thread <id>" "dispatch request: <brief>"
bin/fleet/arm-send.sh <machine> "<line>"                    # the holder of another machine
```

When the operator told the thread to dispatch, `eindri-start.sh` works from the thread too. Pass
`--sender "cloudroom thread <id>"` so the worker's answers are addressed to it. Then tell the holder it was
dispatched, as in section 5.

**The herdr gate (fixed 2026-12-13).** A Cloudroom thread, a unit or a cron has no `HERDR_ENV`, because it is not
inside a herdr pane, even while the herdr server runs. Before this fix, `eindri-start.sh` failed with
`error: no herdr session — cannot seat an Eindri`. Now it asks whether the server answers (`herdr workspace list`).
When it does, the worker is seated in a **tab**, never a pane split: outside a pane, herdr's "current pane" is the
operator's focused pane. When the server does not answer, the dispatch is still refused. On an older pin that lacks
the fix, hand the errand to the holder (section 5, choice 1). Do not export `HERDR_ENV=1` by hand.

### A thread that sends a Cloudroom worker instead

Cloudroom has its own workers: `room-cli thread spawn --parent-self …`. Those are not Eindri. They have no Ymir
record, no claim and no sender road. Use them only when the work belongs to Cloudroom. Never send both a Cloudroom
child and an Eindri for the same errand.

### A Cloud thread

A Cloud thread runs on Cloudroom's VM. It has no Ymir pin and no road to the fleet's arm holders. Its road is its
parent:

```bash
room-cli thread tell --parent "<result or request>"
```

The Local parent carries the line to the holder with `rodd-arm.sh tell`. Do not try to reach a machine's arm from
a Cloud thread.

### When room-cli times out

`room-cli` talks to the Cloudroom server. When the relay between the server and a machine drops, its commands hang
until they time out. Measured on 2026-12-13.

- Bound every call: `timeout 30 room-cli status --json`. If it times out, the relay is down. Do not loop on it.
- Check the machines: `timeout 30 room-cli machine list`. A thread cut off from its host daemon is retried with
  `room-cli thread retry <thread>`; its worktree keeps what it wrote.
- Retry an unconfirmed spawn only with the **same** `--request-id`. A new id makes a second thread.
- Ymir's own roads do not pass through Cloudroom. While the relay is down, reach the holder with
  `rodd-arm.sh tell` on the machine, or `arm-send.sh` / `fleet-tell.sh` across machines.
- If the same call fails twice, stop and write down what blocked you.

## 8. Across machines

- Every machine has its own arm holder. `bin/fleet/arm-send.sh --who` lists them.
- The roads come from the fleet registry in the home (`hodd/data/fleet.json`): a user and a tailnet name for each
  machine. `arm-send.sh` and `fleet-tell.sh` use them over ssh, under a timeout. A machine with no road in the
  registry is reported, never guessed.
- A worker for another machine is dispatched **on** that machine, by its holder: hand the errand to that holder.
  The line carries the sender, so the worker answers across the fleet.
- `fleet-tell.sh` reports one row per target. `arm=handed` means the wire took it. `typed=yes` means it fell back to
  the agent's pane. When a machine's arm is not held, the sender's own queue gets a wake saying so.

## Quick map

| I want to | Command |
|---|---|
| know who holds the arm here | `bin/voice/rodd-arm.sh who` |
| know who holds it everywhere | `bin/fleet/arm-send.sh --who` |
| ask the holder here to do something | `bin/voice/rodd-arm.sh tell --from "<me>" "<line>"` |
| ask another machine's holder | `bin/fleet/arm-send.sh <machine> "<line>"` |
| send a worker (holder only) | `bin/agents/eindri-start.sh "<brief>" --role <r> --project <p>` |
| make sure nobody else is on it | `herdr agent list` · `bin/agents/claim.sh list --fleet` |
| steer a worker | `bin/agents/eindri-send.sh --from "<me>" <pane> "<line>"` |
| steer one on another machine | `bin/fleet/fleet-tell.sh --steer --to <machine>:<errand> "<line>"` |
| answer my sender | `bin/agents/reply.sh --errand <id> "<result>"` |
| reach the helm from a Cloud thread | `room-cli thread tell --parent "<line>"` |

## CHANGE LOG

- **2026-12-13** — written by an Eindri (errand skill-helm-arm-eindri-cloudroom), at the operator's word: *"We need a
  skill for how the helm and Ymir works with arm holders and Eindri in Cloudroom, fleet wide."* Built from the
  contract topic `workers-and-dispatch.md`, `rodd-arm.sh`, `arm-send.sh`, `fleet-tell.sh`, `eindri-start.sh`,
  `herdr-run.sh`, `eindri-send.sh`, `reply.sh`, the home's machines-and-Cloudroom runbook and the Cloudroom
  `room-cli` skill. Carries three lessons measured that day: the herdr gate outside a pane (fixed in the same PR),
  the double dispatch, and room-cli timing out when the relay drops.
