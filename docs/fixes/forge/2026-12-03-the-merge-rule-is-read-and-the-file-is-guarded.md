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

> [!IMPORTANT]
> The live home's `config/permissions.yaml` is a copy of the example: `merge.default_stage: stable`, so `click`. Once
> this is merged and pinned, the heart stops merging any project that has no stage of its own. To keep today's
> behaviour, set `merge.default_stage: dev` in that file (plan 394, §6 question 1).
