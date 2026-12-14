# Modes — install a way of working

A mode is one way of working that anyone can set up: a runbook, its config, and the commands it uses. It carries no
private fact. Your own names are filled in from your own home.

## The commands

```bash
bin/agents/mode.sh list                 # the modes on the shelf
bin/agents/mode.sh install sweep        # copy it into your home
bin/agents/mode.sh update               # renew the copies you have not edited
bin/agents/mode.sh check sweep          # prove it is whole
```

## What a mode writes

| What | Where in your home | If it already exists |
|---|---|---|
| the runbook | `hodd/docs/runbooks/<mode>.md` | renewed only if you have not edited it |
| the config | `config/<file>` | never touched |
| the record of what was installed | `modes.json`, beside your config | updated |

`update` runs as part of the nightly renewal, for installed modes only.

## The first modes

| Mode | What it does |
|---|---|
| `sweep` | brings every open pull request into main: one sweep worker, one judge, one rework worker |
| `arm-holder` | what the session holding the arm does with each kind of wake |

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
