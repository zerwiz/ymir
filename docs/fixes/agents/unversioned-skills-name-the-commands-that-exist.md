## agents · unversioned · 2026-12-14 — the skills name the commands that exist

### Why

Seven skills (`vor-diagnostics` among them) told a worker to run `bin/brokk-*.sh` commands that no longer exist. The
scripts live at `bin/backend/fm-*.sh`. The daily `skill-smoke` job went red on them.

### Now

Every skill page names the script at its present path.

### Verified

`bash bin/agents/skill-smoke.sh`: 0 skills name a command that is gone (7 before). The smoke job is itself the guard.

### Files

- `.agents/skills/**` (the pages listed in the diff)
