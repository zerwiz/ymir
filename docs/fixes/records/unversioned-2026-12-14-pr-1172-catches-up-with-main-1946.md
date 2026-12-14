## records · unversioned · 2026-12-14 — PR #1172 catches up with main

### Why
#1172 turned CONFLICTING with main as other PRs merged, on woven indexes.

### Files
- the merge of `origin/main`; the woven indexes it collided on, rebuilt once in the tree

### What
`origin/main` is merged in with the per-file merge driver off. No hand-written file conflicted; the indexes were
rebuilt with `bin/gates/inventory.sh` and `bin/gates/capabilities.sh` inside this tree.

### Verified
No unmerged path after the merge; `bin/gates/inventory.sh --check` is clean; the guards pass for the files this
push touches.
