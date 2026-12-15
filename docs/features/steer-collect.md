# Steer collection — what you said to your agents, kept for the house to learn from

The first step of learning from your steering: your own turns are gathered from the session stores into your home.
Nothing is sent anywhere and no model is called.

## The command

```bash
python3 bin/records/steer_collect.py --dry-run     # how many turns it would keep
python3 bin/records/steer_collect.py               # write them
```

## What it keeps and what it drops

| Kept | Dropped |
|---|---|
| your turns in pi and Claude Code, with the agent's line before each | turns stamped from an agent or a script |
| | the first turn of a worker's session (its brief) |
| | any turn that looks like it carries a secret |
| | everything from a confidential or vault folder |

It writes `hodd/memory/steers/<seat>.jsonl`, appending, and remembers where it stopped in `state/`.

## Not yet

Telegram (the home logs only what was sent to you), OpenCode, Hermes, the nightly clock, and the steps that group and
propose from these turns.

## CHANGE LOG

- 2026-12-14 — plan 355 step 1: written with the collector.
