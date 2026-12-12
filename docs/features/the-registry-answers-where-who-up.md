# Where is it, who runs it, is it up

**What it is.** One index of the whole fleet, answered by one command. It is generated from the records the house
already keeps. Nobody types it.

**Why it exists.** Finding one fact used to mean several commands on several machines: which seat has the card, where an
errand runs, where a repository is cloned, whether a door is down or only switched off.

## The commands

```bash
ymir registry                     # the seats that answered, a count per kind, the machines
ymir registry machine             # every machine: roles, GPU, harnesses, models, disk
ymir registry errand              # every errand on every seat, the running ones first
ymir registry door                # record doors, hosted services, tunnels
ymir registry repo gimle          # one kind, narrowed by words
ymir registry whiteboard          # every kind that holds the word
ymir registry --json team         # the same answer for a program
```

On a machine with no `uv`, say `python3 -m ymir registry` from the Ymir tree.

## The kinds

| Kind | Comes from |
|---|---|
| machine | `fleet.json` and each machine's capability record |
| errand | every seat's `state/*.meta`, matched to its herdr pane |
| agent | herdr panes that no errand claims |
| repo | `identity/projects.yaml`, checked against the clones each seat holds |
| plan | the plan ledger |
| door | the record doors, `identity/services.yaml`, the desk's switches |
| team | `data/teams.yaml` |
| feature | the feature catalogue, by entry ID such as `04-009` |

## Reading the UP column

| Value | Meaning |
|---|---|
| `up` | measured, and it answered |
| `down` | measured, and it did not |
| `off` | switched off at the desk. Not a fault |
| `unknown` | nobody could ask. Never read it as down |
| `gone` | an errand with no pane and no finishing mark |
| `done` | a finished errand |
| `missing` | a repository names a clone that is not there |

A plan shows its own state (`open`, `building`, `blocked`, `done`), and a feature shows `listed`.

## Where it is written

The heart asks every machine over ssh every five minutes and writes `<state>/registry/index.json`. The first line of
every answer says how old it is and which seats answered.

Another machine reads it from the heart, with its door token. When the heart does not answer, the command uses an index
written on this machine and says so. `ymir registry write` writes one.

## The API

On the heart: `GET http://127.0.0.1:11752/registry`, narrowed with `?kind=door&q=whiteboard`, and `GET /health`. It only
reads, and listens on loopback only. Other machines reach it through the token ward, on port 31752 (the ward publishes a
door at port + 20000), which refuses a request without a seat's bearer token.

## Raising it

```bash
bin/fleet/fleet-ensure.sh ensure
```

## CHANGE LOG

- 2026-12-11 — the page was written with the verb (plan 312).
