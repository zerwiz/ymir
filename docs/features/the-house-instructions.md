# Instructions in the House gate — what every agent loads, and your own

## What it is

Every agent on a seat — pi, Claude Code, Codex, Cursor, Gemini CLI, Hermes — reads one rendered file. The
render is the seat's header (its name, the operator's name, the laws that must never be lost), then the
shared contract (the repo's `AGENTS.md`, from the pinned runtime), then **your own instructions**.

The Instructions room (`#/house/instructions` in Hlidskjalf) shows all of it and lets you edit your part.

## Your two files

| File | Who loads it |
|---|---|
| `$YMIR_HOME/hodd/identity/instructions.md` | every agent on every seat (each seat renders it on its next render or update) |
| `$YMIR_HOME/hodd/identity/instructions.<host>.md` | only the agents on that seat |

They ride after the contract, under *The operator's own instructions*. They add to the contract; where they
seem to differ, the contract's laws stand and the agent asks you. An empty file adds nothing.

## How to use it

- **See what loads:** the top table names each harness file, what it resolves to and its state —
  *reads this seat's render*, *reads something else* (a link elsewhere, or a real file), *harness here, file
  missing*, *harness not installed*.
- **Write:** choose *For every seat* or *For this seat only*, write plain sentences, and press *Save and
  render into every harness*. The room writes the file, runs `bin/seat/seat-surface.sh` (render and link
  every harness) and then `bin/seat/seat-surface.sh --check`. If either refuses, the old text is put back and
  rendered again, so no harness is left on a render the check refuses. The change is shipped to your home.
- **Check:** *Check every harness* runs the check alone and lists each line as pass or FAIL.
- **Read:** the render every harness reads is shown on the right; the shared contract and Claude Code's
  render (which imports the contract) fold open below it. The contract is read-only here: it is public and
  changes by pull request.

## The JSON routes

```
GET  /api/house/instructions          {seat, files: {all, seat}, surfaces[], renders, core, check}
POST /api/house/instructions/check    {ok, lines[{ok, line}]}
POST /api/house/instructions/save     {scope: "all" | "seat", body}  ->  {ok, check, shipped} | 409 with the old text restored
```

## From a terminal

```bash
$EDITOR "$YMIR_HOME/hodd/identity/instructions.md"
bin/seat/seat-surface.sh && bin/seat/seat-surface.sh --check
bin/seat/seat-surface.sh --surfaces      # every harness file, what it resolves to, its state
```

## Limits

- Instructions over 64 KB are refused: every agent loads them on every turn.
- Another seat picks up the shared file on its own next render (an update, or `bin/seat/seat-surface.sh` there).

## If it does not work

- *"the render or its check refused this text"* — the seat has no identity in the roster, or the render lost
  a law; the lines under the editor name which. Your old text is back.
- *NOT shipped* — the change is on this seat; `bin/vault/home-sync.sh status` says what waits.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 2): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-instructions-room.md`.
