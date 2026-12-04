# A kind the home names is seated by the sdk-tui adapter

## What went wrong

A worker could only be seated as `pi`, `opencode` or `claude`. A terminal coding agent built on an agent SDK could not
be sent on an errand: no road knew its flags, its first message, its policy or its turn end. Its name is also a
private project name, so it could not be written in this tree at all.

## What changed

- **The name lives in the home.** `config/harness-kinds` in the home maps a private kind name to a public adapter,
  its program (resolved by PATH), its variable prefix, its config folder and an install hint. One door reads it:
  `bin/seat/harness-kind.sh` (`resolve`, `adapter`, `list`, `comms`). `eindri-start.sh --kind <that name>` works
  as written; the name never enters the code.
- **One launcher.** `bin/seat/sdk-tui-launcher.sh` owns the shape:
  - the Claude Code road by default (`--claude-code --model sonnet`, or `opus` for `--effort high|xhigh|max`),
    the only road that uses a Claude subscription, through the real `claude` program; or the OpenCode road
    (`--login opencode-go|opencode-zen --model <id>`). Any other model is refused (exit 3): a Claude model is
    judged by `claude-seat.sh model` (the allow-list), an OpenCode token by `catalog.sh --has` and the allow-list;
  - `--mode auto`, with Auto's one-time confirmation written for the worktree in the program's own
    `permissions.json` (every other key kept), and the worktree trusted (`<program> trust`);
  - the brief as a one-run prompt template that runs at start (`--prompt-template <file> --prompt-template
    eindri-brief`), `$` doubled, because the program takes no prompt argument;
  - the house extension `ymir.eindri` (`.agents/harness/sdk-tui/extensions/ymir-eindri/`), granted by the launcher:
    its `stop` hook will not let an errand end without its report (`answer.sh guard`, exit 2 → the next prompt,
    once per turn) and hands the turn to `reply.sh --turn-end`. It takes the pane's variables from its parent,
    because the program runs a hook with a cleared environment.
- **Every road that takes a kind:** `herdr-run.sh` (judges the model before a worktree or a pane is made, then
  runs the line in the pane and proves the seat with `seat-prove.sh`; new `--effort`), `eindri-start.sh` (help,
  model source, the engine-decline list, `--effort` to herdr-run, the tmux fallback), the engine
  (`harness.py`: `ADAPTERS`, `kind_adapter`, the launcher's line with `YMIR_ERRAND_ID`; `seat.py` passes the
  worktree and leaves the allow-list check to the launcher), `agent-run.sh` (one turn with `<program> run -p`),
  `agent-census.sh` (the program's process names from `harness-kind.sh comms`).

## Two extension points the program lacks (written down, not worked around)

1. **A writable root for its sandbox.** `--sandbox workspace-write` hides `$HOME` and makes `.git` read-only, and
   neither the flags nor the config offer an extra writable folder or `git_writable` (it exists only inside the
   executor). A sandboxed worker can therefore neither commit nor run `eindri-acclaim.sh` and `reply.sh`, which
   write `$YMIR_HOME/state` and reach the herdr socket. Needed: a published `[sandbox]` key (or flag) for extra
   writable roots and for `git_writable`. Until then the seat runs `--sandbox off`, the published choice; the
   policy and its floor still apply.
2. **Extension hooks on the Claude Code road.** The `--claude-code` road starts `claude` with its hooks off and
   loads no extension, so `ymir.eindri`'s `stop` hook fires only on the program's own agent (the OpenCode road).
   On the Claude Code road the worker still ends with the terminal act and `reply.sh` (both in its brief); the
   automatic turn-end answer and the report guard wait for the program to fire its own `stop` and `session_end`
   hooks on that road too.

Also seen, outside this change: `bin/seat/claude-seat.sh model` answers its table header, not a name, on a machine
with no allow-list (a warning line moves the row it reads). The launcher falls back to the alias in that case.

## Proof

- `bin/agents/tests/test_sdk_tui_kind.sh` — 28 checks, fenced: the resolver, the model road and its refusals, the
  absent-program hint, the line, the template's escape, Auto confirmed with other keys kept, trust and grant, the
  hook's turn reader and its guard, the engine's resolution, line and refusal.
- `src/ymir_runtime/tests/test_harness.py` and `test_seat.py` pass. (`test_allow.py` has two failures that the
  base commit has too.)
- Live, on this machine: a worker of the home's kind was seated with `eindri-start.sh --kind <kind> --role sindri`
  in a scratch repository. herdr listed the pane as that agent (`working`, then `idle`). The worker added the README
  line, committed it on its own branch, ran `eindri-acclaim.sh --terminal done --evidence 'git log --oneline -1'`
  and sent its sender the result with `reply.sh`, which the sending machine checked against git.

## CHANGE LOG

- 2026-12-03 — written with the change.
