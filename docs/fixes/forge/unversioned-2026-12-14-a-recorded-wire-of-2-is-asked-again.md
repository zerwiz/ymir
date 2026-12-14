## forge · unversioned · 2026-12-14 — a recorded wire of 2 is asked again

### Why
The judge's item on #1175 (`96f309d14`, round 6): `tripwire()` in `bin/forge/judge-merge.sh` returned 2 at once for any
recorded `wire=` line whose code was not 0 or 1, and `judge_place.py pull()` records a 2 from a transient fault (an ssh
timeout, a seat briefly away) and never records again. One bad moment while fetching held a valid remote APPROVE for
good, and it reached the helm only after `YMIR_JUDGE_MAX_AGE`.

### Files
- `bin/forge/judge-merge.sh` (`tripwire()`)
- `bin/forge/tests/test_judge_merge.sh` (three cases in 6h)

### What
Only a recorded 0 or 1 is trusted. Any other recorded code is logged as "the answer recorded at fetch was no search"
and falls through to `tripwire_far`, the live ask of the judge's seat. `wire_hold` still bounds a tree that stays
unsearchable, so a gone tree holds and wakes the helm once past the bound.

### Verified
`bash bin/forge/tests/test_judge_merge.sh`: 132 passed, 0 failed. With the old `judge-merge.sh`: 131 passed, 1 failed
("a recorded wire of 2 is final"); the two hold cases pass on both, as they should.
