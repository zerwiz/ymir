## forge · unversioned · 2026-12-14 — #1193 catches up with main

### Why

`bin/forge/tests/test_rework_spawn.sh` conflicted with #1163, which appended the plan-407 rework-ceiling cases at the
same tail of the file where this branch added its own.

### Now

- `main` is merged into the branch. Both blocks are kept: the ceiling cases first, then this branch's cases.
- The `bin/*/INDEX.md` files the merge driver owed are rewoven from the merged tree.

### Verified

- `bash bin/forge/tests/test_rework_spawn.sh`: 74 passed, 0 failed.
- `bash bin/forge/tests/test_judge_merge.sh`: 138 passed, 0 failed.
- `bash bin/gates/guards/registers-guard.sh`: both generators current.
- `git -c merge.regenerate.driver=false merge-tree --write-tree HEAD origin/main`: exit 0.

### Files

- `bin/forge/tests/test_rework_spawn.sh`
- `bin/*/INDEX.md`
