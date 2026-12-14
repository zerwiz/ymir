## ward · unversioned · 2026-12-14 — PR #1183 catches up with main

### Why
PR #1183 was approved at `35fabfe29`, then turned CONFLICTING when #1148 and #1158 merged, so it could not be sealed. Approved again at `349a59040`, it conflicted once more when #1163 merged.

### Files
- the merge of `origin/main` into this branch
- the woven indexes the merge collided on (regenerated)
- `bin/ward/tests/test_alarms.py` (made executable: the rules-compliance ward refuses a new door without `+x`)
- `docs/features/report-a-problem.md` (a CHANGE LOG section: RULES/06 refuses a new document without one)

### What
`origin/main` is merged in. Only woven indexes collided; they were rebuilt once inside this tree with
`bin/gates/inventory.sh` rather than once per file by the merge driver.

### Verified
No hand-written file conflicted. `bash bin/gates/guards.sh --base origin/main` passes for the files this push touches.
