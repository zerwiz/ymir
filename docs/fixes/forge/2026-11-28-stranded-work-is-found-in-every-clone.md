## forge · unversioned · 2026-11-28 — work on no remote is found in every errand clone, and can be rescued

### Why
Sága's landing rows measure one checkout and its branches. On one machine on 2026-11-28 a finished commit stood on a
detached HEAD in a second clone, and the digest read `clean: … no local commit is stranded`. Files that were never
committed were not looked at at all.

### What changed
- `bin/forge/stranded.py` (new): `list` and `summary` read every clone the errand records name, every worktree HEAD
  (detached too) and every local branch; `rescue --into <checkout> [--apply]` fetches stranded commits into new local
  `stranded/…` branches. It never pushes, never commits, never overwrites a ref and writes nothing in the source.
- `bin/time/saga-land-warnings.sh`: the `clean` row now claims only what it measured and names the wider door.
- `bin/gates/checks.d/0555-stranded-work.sh` seats the test.

### Proof
- `bin/forge/tests/test_stranded.sh`: 17 checks pass.
- A read-only run on one machine found the detached commit above and an uncommitted worktree beside it.

### Still owed
- The session digest does not run the keeper: one run took about 15 seconds across that machine's clones.
- Nothing runs it on a clock, and it opens no pull request: gathering stays a hand's act.
- The cross-repository pull request queue, the shared Actions and the stale-branch recommendations are not built.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
