## fleet · unversioned · 2026-12-14 — PR #1194 catches up with main

### Why
#1194 conflicted with main in `ymir/homedoor/client.py` and `common.py`: main's #1192 had landed the same fix (one
git call for all held files, P-0107) in its own form while this branch carried another.

### Files
- the merge of `origin/main` into this branch; `ymir/homedoor/` is main's
- `docs/fixes/home/2026-12-14-the-home-door-asks-git-once-not-per-file.md` (says only the test lands; CHANGE LOG)
- the woven indexes the merge collided on (regenerated once in the tree)

### What
Main's home door is kept and this branch's copy dropped. Its test in `tests/core/test_homedoor.py` stays and guards
#1192's code. The governor-heat and stale-judge-claim parts of #1194 are unchanged.

### Verified
`uv run --with pytest python -m pytest -q tests/core/test_homedoor.py`: 29 passed.
`bash bin/fleet/tests/test_room_governor.sh` and `bash bin/agents/tests/test_review_stale_claim.sh` pass after the merge.
