# Forge: the judge's door obeys the project's merge rule, and no agent writes the permissions file

**Plan 394, the merge half of step 2 and design point 4. Built 2026-12-03.**

## Why

`merge.*` in the permissions file was declared and not enforced, so `merge.rule: never` stopped no merge. Nothing kept
an agent from editing the file that says what agents may do.

## What changed

- `bin/forge/judge-merge.sh`: on a valid APPROVE it asks `bin/records/permissions.sh effective --project <id>` (the
  id comes from the registry by `owner/repo`).

  | `merge.rule` | What happens |
  |---|---|
  | `keeper` | It merges, as today. |
  | `click` | No merge. The PR gets one comment saying the merge is the operator's. |
  | `never` | No merge. One comment says nothing merges. |
  | no permissions file | Today's road. |
  | an invalid file | No merge. |

- `.claude/hooks/permissions-write.sh` (new), seated by `bin/seat/harness-extensions-install.sh` as
  `claude-permissions-write` on `Write|Edit|MultiEdit`. A write to `<home>/config/permissions.yaml` (or
  `$YMIR_PERMISSIONS`) is denied, and the decision road is named instead.

## Tests

- `bin/forge/tests/test_judge_merge.sh`: click, never, keeper and an invalid file.
- `bin/records/tests/test_permissions.sh`: the guard denies the file, passes another path, and guards a file named by
  `YMIR_PERMISSIONS`.

## The live home, and the default stage (corrected 2026-12-04)

An earlier version of this note said the live home's `config/permissions.yaml` was a copy of the example with
`merge.default_stage: stable`. That was false: the heart's home carries **no** permissions file, so the door keeps
today's road (`keeper`) and merging this changes nothing there.

The fallback was the wrong road as well: with a file that set no stage, a project fell to `stable` → `click`, and the
heart would have stopped merging it against the fleet's standing merge rule. The fallback stage is now `dev`
(`keeper`, "today's road"), the example ships `merge.default_stage: dev`, and `permissions.sh effective` names
`bin/forge/judge-merge.sh` as the reader of `merge.stage` and `merge.rule` instead of "declared, not enforced".
A stricter default waits for the operator's answer to plan 394 §6 question 1.

`test_judge_merge.sh`'s keeper case now asserts the door's decision (the rule gate passes, nothing is settled or
posted as click or never), because the inherited fake stops every merge at the tier step; it turns red when the door
refuses keeper. `test_permissions.sh` asserts the empty-file merge default is `dev`/`keeper`.
