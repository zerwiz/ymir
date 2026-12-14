## ward · unversioned · 2026-12-14 — PR #1183 catches up with main a second time

### Why
#1183 was approved at `349a59040` (the first catch-up) and turned CONFLICTING again when #1163 merged, on woven
indexes only.

### Files
- the merge of `origin/main`; the woven indexes it collided on, regenerated once in the tree

### What
`origin/main` is merged in. No hand-written file conflicted; the indexes were rebuilt with `bin/gates/inventory.sh`
and `bin/gates/capabilities.sh` inside this tree.

### Verified
No unmerged path after the merge. `bash bin/gates/guards.sh --base origin/main` passes for the files this push touches.
