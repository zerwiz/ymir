# The library of modes

A **mode** is everything one way of working needs, in one folder, with no private fact in it (plan 347).

```bash
bin/agents/mode.sh list                 # the modes on the shelf
bin/agents/mode.sh show <mode>          # what one is for
bin/agents/mode.sh install <mode>       # copy it into your home, filled from your own facts
bin/agents/mode.sh update [<mode>]      # renew the copies you have not edited
bin/agents/mode.sh check [<mode>]       # prove the shelf and your install are whole
```

## The shape of a mode

| File | What it holds |
|---|---|
| `MODE.md` | front matter `name`, `description`, `doors` (the commands it uses); then what it is and when to use it |
| `runbook.md` | the runbook, with `{operator}` and `{heart}` where a name belongs |
| `templates/` | optional task texts for briefs |
| `config/<file>.example` | optional home config; installed as `config/<file>` only where none exists |

A mode never ships its own copy of a door. It names the door, and `check` proves the door is there.

## CHANGE LOG

- 2026-12-14 — errand plans-346-361: page written with its change.
