## forge · unversioned · 2026-12-14 — PR #1163 catches up with main

### Why
PR #1163 was approved at `1af41bba4`, then turned CONFLICTING when #1148 and #1158 merged, so it could not be sealed.

### Files
- the merge of `origin/main` into `eindri/land-loop`
- `bin/records/INDEX.md`, `bin/time/INDEX.md`, `bin/vault/INDEX.md`, `bin/voice/INDEX.md` (woven, regenerated)

### What
`origin/main` is merged in. Only woven indexes collided; they were rebuilt once inside this tree with
`bin/gates/inventory.sh`, instead of by the merge driver, which rebuilds the whole inventory once per file.

### Verified
No hand-written file conflicted. `bash bin/gates/guards.sh --base origin/main` passes for the files this push touches.
