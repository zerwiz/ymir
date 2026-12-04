# Permission settings: one file you set

This page explains the permissions file and what reads it today.

## What it is

You keep one file, `config/permissions.yaml`, in your private home. Its shape is `config/permissions.schema.json`.
Start from `config/permissions.yaml.example`. Without the file, every door keeps its own setting.

## The commands

| Command | What it does |
|---|---|
| `bin/records/permissions.sh check` | Validates the file and names every section nothing reads yet. |
| `bin/records/permissions.sh effective --project <id>` | Prints each setting, its value and the line it comes from. |
| `bin/records/permissions.sh explain <agent> --on <role> --project <id>` | The same, in sentences, for one agent. |
| `bin/records/permissions.sh get review.model` | Prints one value. |

The reader writes nothing. An invalid file answers nothing, and the message names the key or the line at fault.

## What is enforced today

| Section | Enforced by |
|---|---|
| `review.harness`, `review.model`, `review.effort` | The review spawn. An invalid file seats no judge. |
| `tools`, `merge`, `autonomy`, `outbound`, `models`, `people`, `review.role` | Nothing yet. They are declared only. |

Setting `merge.rule: never` today does **not** stop a merge.

## Where a value comes from

| Setting | Order |
|---|---|
| a project's stage | the file's project entry, then the project registry's lifecycle, then `merge.default_stage`, then `stable` |
| anything unset | the cautious value: tools `ask`, autonomy `ask`, outbound `ask`, merge `click` |
| the judge | `YMIR_REVIEW_*` for one run, then this file, then the agent roster |

## CHANGE LOG

- **2026-11-28** — written with the change it describes.

## 2026-12-03 — the merge rule is obeyed, and the file is yours alone (plan 394)

- **`merge.rule` now acts.** On a valid approval, the judge's merge door reads the project's rule. `keeper` merges.
  `click` leaves the merge to you, and the PR says so. `never` merges nothing. With no file, today's road holds.
  This supersedes the "declared only" row above for `merge`: `permissions.sh effective` names
  `bin/forge/judge-merge.sh` as the reader of `merge.stage` and `merge.rule`.
- **A project with no stage keeps today's road.** With no stage set anywhere (no project entry, no registry lifecycle,
  no `merge.default_stage`), the stage is `dev`, so `keeper`: the heart merges, the same as with no file. The example
  file ships `merge.default_stage: dev`. Set `stable` (you click) for a project, or as the default, when you want it.
- **No agent writes this file.** A Claude Code write to it is denied, and the agent is told to raise a decision
  (`bin/agents/decision.sh ask …`) for you to answer.
