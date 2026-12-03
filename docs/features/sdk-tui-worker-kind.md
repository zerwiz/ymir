# Workers of a kind the home names (the sdk-tui adapter)

## What it is

A worker (an Eindri) can run on more than `pi`, `opencode` and `claude`. A terminal coding agent built on an agent
SDK can be sent on an errand too. It is seated in a herdr pane in its own worktree, takes the brief as its first
message, works in Auto mode, ends with the terminal act and answers whoever sent it.

Such a program often carries a private name. That name is never written in the public tree: the home names the kind
in one line, and maps it to the public adapter `sdk-tui`.

## What you need

- The program installed and on PATH (its own installer).
- For the default road, Claude Code installed and signed in. The program asks the real `claude` program to think.
- One line in the home's `config/harness-kinds`:

  ```
  # <kind> <adapter> <program> <env-prefix> <config-folder> [install hint…]
  mykind sdk-tui mykind MYSDK mysdk run scripts/install.sh from its SDK checkout
  ```

## Do it

```bash
bin/agents/eindri-start.sh "<request>" --kind mykind                    # thinks on sonnet
bin/agents/eindri-start.sh "<request>" --kind mykind --effort high      # thinks on opus
bin/agents/eindri-start.sh "<request>" --kind mykind --model opencode-go/<id>   # the program's own agent
bin/seat/harness-kind.sh list                     # every kind, and its adapter
bin/seat/sdk-tui-launcher.sh check --kind mykind  # the program is there and offers the flags the seat uses
```

## What you see

- herdr shows the pane as the program's agent, working and then idle.
- The worker's commit lands on its own branch. Its report and its answer reach the sender.
- A model the program does not serve here is refused before any pane opens, with the reason.

## Limits

- The worker runs with the program's sandbox off. Its sandbox has no writable root for the house's state folder or
  for `.git`. Its policy (Auto) and its safety floor still apply: push, network and publishing still ask.
- On the Claude Code road the program fires no extension hooks. There the worker answers by the commands in its
  brief; the automatic turn-end answer works on the program's own agent.

Fix note: `docs/fixes/harness/2026-12-03-a-home-kind-is-seated-by-the-sdk-tui-adapter.md`.

## CHANGE LOG

- **2026-12-03** — written with the change it describes (a kind the home names is seated by the sdk-tui adapter).
