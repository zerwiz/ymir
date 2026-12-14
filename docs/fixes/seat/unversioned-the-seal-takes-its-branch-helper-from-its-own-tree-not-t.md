## seat · unversioned · 2026-12-14 — the seal takes its branch helper from its own tree, not the overridable root

### Why
bin/agents/pr-seal.sh:545 sourced merge-method.sh from $ROOT, and $ROOT honours BROKK_ROOT_OVERRIDE. A seat whose environment carried a stale override (on this machine the profile named ~/ymir, 264 commits behind) sourced an old helper with no delete_branch_flag, so every judge-road merge printed "delete_branch_flag: command not found" and silently kept the branch — seen on #1129, #1132, #1147 and bilskirnir#48, and reported again by the judge that merged #1179.

### Files
- `bin/agents/pr-seal.sh`