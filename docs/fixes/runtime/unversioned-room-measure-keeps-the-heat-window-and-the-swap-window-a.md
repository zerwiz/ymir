## runtime · unversioned · 2026-12-14 — room_measure keeps the heat window and the swap window after merging main

### Files
- *(none named)*
## What changed

Merging main (#1280) into the batch replaced bin/fleet/room_measure.py with main's copy, which dropped #1194's heat
window (HEAT_WINDOW_S, heat_window) and failed test_room_governor's spike and sustained-heat cases. The merged file
keeps both: the heat window over a 60 s sample window and main's swap counters over ROOM_SWAP_WINDOW_S.
Proof: bin/fleet/tests/test_room_governor.sh 56 passed, 0 failed.
