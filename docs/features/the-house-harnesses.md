# Harnesses in the House gate — the harness CLIs on every seat, and their update

## What it is

The Harnesses room (`#/house/harnesses` in Hlidskjalf) shows, for every seat, the version of each harness CLI —
pi, Claude Code, Codex, OpenCode and Hermes — the newest one, and the road it was installed by. Each has an
**Update <harness> on <seat>** button that updates it through that same road.

## One road per install

A harness is updated by the road that put it there, never a second install beside it:

| Road | How it is recognised | The update |
|---|---|---|
| **mise** | the binary is a mise shim or lives under mise's installs | `mise upgrade <tool>` |
| **npm** | the binary lives under the global npm prefix | `npm install -g <package>@latest` |
| **its own updater** | neither | the harness's own command (`claude update`, `codex update`, `opencode upgrade`, `hermes update`, `pi update self`) |

The commands come from each harness's descriptor (`.agents/harnesses/<name>.yaml`, its `cli:` block), so the
door names no harness of its own. pi is found through the house's pi resolver and looked at past its door
script, so its road is the real binary's.

*Newest* is read from mise (`mise latest`) or npm (`npm view`). A harness that updates itself does not say what
its newest is, so the room shows *newest not known* — never a guess, never 0.

## Every seat

This seat answers in place. Every other seat in the fleet registry is reached over the fleet's road
(`bin/fleet/road-lib.sh`) and answers with **its own** pinned copy of `bin/seat/harness-cli.sh`. A seat that
does not answer says why; a seat whose Ymir is older than this door says *this seat runs a Ymir older than
harness-cli.sh*.

## How to use it

- Read the table per seat: *up to date*, *<version> is out*, *newest not known*, *not installed*.
- Press **Update <harness> on <seat>**, confirm the command it shows, and wait: the room reads every seat again
  before it answers, so the new version is on the screen when the button comes back.
- **Read every seat again** refreshes the tables (they are remembered five minutes).

## From a terminal

```bash
bin/seat/harness-cli.sh versions             # this seat
bin/seat/harness-cli.sh seats --json         # every seat, over the road
bin/seat/harness-cli.sh update claude        # this seat, by its road
bin/seat/harness-cli.sh update codex --seat <seat>
```

## The JSON routes

```
GET  /api/house/harnesses          {reading, at, seats[{seat, self, answer: {harnesses[{name,label,road,path,version,newest,update}] | error}}], updates}
POST /api/house/harnesses/refresh  read every seat now
POST /api/house/harnesses/update   {harness, seat}
```

## Limits

- An update of a harness that is running in a session takes effect in its next session.
- Installing a harness that is absent is the operator's choice and is not offered here (*not installed*).

## If it does not work

- *"did not answer"* — the fleet's road to that seat is down; `bin/fleet/roads.sh` shows the roads.
- *"the update … failed"* — the road's own words follow (a network failure, or a tool that needs a password).

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 5): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-harnesses-room.md`.
