# The context gauge — how much a seat loads before it reads its task

Too much context costs tokens on every turn. Too little and the agent guesses. The gauge says which.

```bash
bin/records/context-gauge.sh --kind coder --dir ~/your-project --brief ~/the-brief.md
```

| Source | What is counted | Bloat when | Too little when |
|---|---|---|---|
| contract | `CLAUDE.md`, `AGENTS.md` and their imports | a file loads twice, or over the ceiling | under the floor |
| skills | the descriptions listed | over the ceiling | |
| mcp | servers configured | one is never called in this project's recent sessions, or too many | |
| brief | the task text | over the ceiling | under the floor |

Sizes are estimates (characters divided by four). The harness's own prompt, tool schemas and hook output are not
measured. Budgets per kind of agent live in your home at `config/context-budget.yaml`. Every harness can ask through
the MCP tool `ymir_context_gauge`.

## CHANGE LOG

- 2026-12-14 — plan 358 Part 1: written with the gauge.
