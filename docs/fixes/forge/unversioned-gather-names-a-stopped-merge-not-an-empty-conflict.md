## forge · unversioned · 2026-12-14 — gather names a stopped merge, not a conflict with no files

### Why

When a hook stopped a clean merge, `gather.sh` threw its output away and reported a conflict with an empty file list.

### Now

With no conflicted file it reports `stopped[1]{branch,reason,worktree}` and shows what git and the hook said. Nothing is
committed past a hook. The exit code and `--continue` are unchanged.

### Verified

`bash .agents/tests/gather.test.sh`: all passed; the three new cases fail on the old script.

### Files

- `bin/forge/gather.sh`
- `.agents/tests/gather.test.sh`
