## fleet · unversioned · 2026-12-14 — the governor fix note's counts are re-run

### Why
The judge's item on #1189 (`42faa66fa`): `2026-12-14-the-governor-reads-an-older-machine-row.md` still gave the suite
counts of an earlier head ("45 passed, 1 failed" before, "46 passed" after). Cases 9 and the held-check fix were added
since, so the counts no longer matched.

### Files
- `docs/fixes/fleet/2026-12-14-the-governor-reads-an-older-machine-row.md`

### What
The Proof line now gives the counts measured on this head: with main's `room.py` 44 passed, 3 failed; at head
47 passed. The other note in this PR (`…-a-held-check-keeps-its-unmeasured-limits.md`) was checked and is true.

### Verified
`bash bin/fleet/tests/test_room_governor.sh`: 47 passed, 0 failed at head; 44 passed, 3 failed with `room.py` taken from
`origin/main`.
