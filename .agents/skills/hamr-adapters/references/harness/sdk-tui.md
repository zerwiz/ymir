# sdk-tui (a kind the home names)

The adapter for an SDK-built terminal coding agent. The kind's own name, program and variable prefix live in the
home's `config/harness-kinds` (`bin/seat/harness-kind.sh resolve <kind>`); none of them is written in this tree.
Verified live on 2026-12-03 with one such program.

## Operating facts

| Fact | Value |
|---|---|
| Launch line | `bin/seat/sdk-tui-launcher.sh print --kind <kind> --cwd <worktree> --brief <file>`; every road calls it. |
| First message | No prompt argument: the brief is a one-run template (`--prompt-template <file> --prompt-template eindri-brief`), run at start; `$` is doubled. |
| Model flag | `--claude-code --model <claude id>` (the real `claude` thinks), or `--login opencode-go|opencode-zen --model <id>`. Anything else is refused by `sdk-tui-launcher.sh model`. |
| Effort flag | `--effort low..max` on the program's own agent; on the Claude Code road it picks opus (high, xhigh, max) or sonnet. |
| Policy | `--mode auto`; Auto's one-time question is answered in the program's `permissions.json` for the worktree before launch. |
| Sandbox | `--sandbox off` (no published writable root for `.git` or the house's state; see the fix note). |
| Trust dialog | None at launch: the launcher runs `<program> trust <worktree>` first. |
| Busy state | herdr detects the program and shows `working`, `idle`, `done`; the program writes a `Status:` line at each phase in a herdr pane. |
| Exit command | `/quit` (Ctrl+D on an empty prompt). |
| Turn end | The `ymir.eindri` extension's `stop` hook (`.agents/harness/sdk-tui/extensions/`): the report guard and `reply.sh --turn-end`. It fires on the program's own agent only; the Claude Code road loads no extension. |
| Process name | The program's, and the program a launcher script `exec`s (`harness-kind.sh comms`). |

## CHANGE LOG

- **2026-12-03** — written with the change it describes (a kind the home names is seated by the sdk-tui adapter).
