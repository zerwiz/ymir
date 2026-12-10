# Runbook — agents and models: who works, in what program, on which model

A worker is three choices put together.

| Choice | Means | Where it is decided |
|---|---|---|
| **figure** | the role: its charter, permissions and tools | `.agents/agents/<figure>.md` and `.agents/roles.yaml` |
| **harness** | the program that runs it: pi, opencode, Claude Code and others | `--kind`, or the figure's row in `agents.yaml` |
| **model** | the mind it runs on | `$YMIR_HOME/config/agents.yaml` |

The public repository names no model for your hardware. The figure cards say *who*; your home says *on what*.

## Figures

`.agents/agents/` is the one place to edit. The harness folders (`.claude/agents`, `.pi/agents`, and the rest) are
links to it.

```bash
bin/agents/figures.sh                    # every figure with its role, model and harness
bin/agents/eindri-role.sh list           # the role table
bin/agents/eindri-role.sh choose "<task text>"
bin/agents/eindri-role.sh for <role|figure>
bin/seat/valknut-load.sh --all           # re-bind after you add or rename a figure
```

`.agents/roles.yaml` maps a role to a figure, the words that summon it and its tools. Adding an agent step by step is
in [agents.md](agents.md).

## Harnesses

```bash
bin/seat/harness-kind.sh list            # the built-in kinds, then any your home names
bin/seat/harness-kind.sh resolve <kind>
```

pi, opencode and claude are built in. A tool whose name is private is declared in your home's `config/harness-kinds`
and seated through a public adapter. What each harness accepts is in [harnesses.md](harnesses.md).

## The lanes: `agents.yaml`

`$YMIR_HOME/config/agents.yaml` gives each figure a lane: a model, and optionally a harness. A figure with no row takes
`default_model`. A per-machine overlay `config/agents.<host>.yaml` merges over it.

```bash
bin/fleet/agents-config.sh init                    # seed from config/agents.yaml.example, once
bin/fleet/agents-config.sh show                    # the current combination
bin/fleet/agents-config.sh roster                  # role → figure → harness → model → tools
bin/fleet/agents-config.sh get <figure> model
bin/fleet/agents-config.sh get <figure> harness
bin/fleet/agents-config.sh resolve                 # exact ids for local models
bin/fleet/agents-config.sh apply                   # publish into the harness config
```

The shipped example sends local models to pi and hosted models to opencode. Your file decides: it may name one harness
for both.

## How a figure gets a model

`bin/model/agent-model.sh` resolves it, first match wins:

| # | Source |
|---|---|
| 1 | `--model` on the command line |
| 2 | `YMIR_<AGENT>_MODEL` in the environment |
| 3 | this machine's overlay, `config/agents.<host>.yaml` |
| 4 | the fleet file, `config/agents.yaml` |
| 5 | the row's `tier:` (fast, balanced, strong, local) |
| 6 | `default_model` |
| 7 | **refusal**. It never guesses |

A model this machine's catalogue does not list is refused by name. A row whose harness is `claude` is checked against
the operator's Claude allow-list instead.

`bin/agents/einherjar-spawn.sh` has its own order: explicit flags, then a named model through
`bin/model/model-resolve.sh`, then `agents.yaml`, then the local-or-hosted rule. Add `--dry-run` to see which source
answered.

An optional dispatch profile can pick harness and model by kind of task:

```bash
bin/fleet/dispatch-profile.sh active          # the active profile, or none
bin/fleet/dispatch-profile.sh validate
bin/fleet/dispatch-profile.sh derive          # write one from this machine
```

The shipped `config/eindri-dispatch.json` is a template with unfilled model names, so it is never active.

## Local rails and online models

| | Local rail | Online |
|---|---|---|
| Runs on | a strong machine of your own fleet | a hosted provider |
| Good for | private work, cheap repeat work | the hardest work, or no suitable GPU |
| Needs | a model server and the rail key (by reference, never inline) | a provider key in your own secrets |
| Limit | `local_concurrency` in `agents.yaml` | your provider's quota and bill |

```bash
bin/model/catalog.sh                            # every model this machine can serve
bin/model/catalog.sh --providers
bin/model/catalog.sh --has <provider/model>     # exit 0 when listed
bin/model/model-resolve.sh resolve "<request>"  # a friendly name to an exact harness and model
bin/model/rail-resolve.sh status                # which rails are live now
bin/model/rail-resolve.sh resolve <alias>       # the URL that serves it
```

`catalog.sh` is the truth about models. A provider table written in prose is not.

## Run one

```bash
bin/agents/agent-run.sh <figure> "<task>"                                    # in this terminal, from agents.yaml
bin/agents/eindri-start.sh "<errand>" --id <errand> --role <figure>          # as a worker in its own pane
bin/seat/herdr-run.sh agent-status                                           # who stands, in what state
```

## Not built yet

| Wanted | State |
|---|---|
| choosing lanes by scoring the same errands across models and harnesses | **PLANNED** (plan 92, with the session table of plan 368) |
| a decision model that scores each failing trace | **PLANNED** (plan 368) |

## If it does not work

| Symptom | Do this |
|---|---|
| the model is refused by name | `bin/model/catalog.sh --has <provider/model>`; fix the row or add this machine's overlay |
| the wrong smith was chosen | pass `--role <figure>` |
| the wrong harness was chosen | pass `--kind <harness>`; it wins over `agents.yaml` |
| a new figure is not seen by a harness | `bin/seat/valknut-load.sh --all` |

## Related

- [models.md](models.md) — setting up providers and local servers.
- [agent-permissions.md](agent-permissions.md) · [harnesses.md](harnesses.md) · [the three loops](loops.md)
- The private map of this fleet's figures, lanes and rails: `$YMIR_HOME/hodd/docs/architecture/`

## CHANGE LOG

- **2026-12-10** — written (errand `runbooks-loops-factories-uis`). Usage read from each command's `--help`.
