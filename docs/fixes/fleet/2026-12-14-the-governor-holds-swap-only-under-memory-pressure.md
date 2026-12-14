## fleet · unversioned · 2026-12-14 — the governor holds on swap only under memory pressure

### Why

A machine with 118 GB of 184 GB available was held on "swap 87 %": its 7 GB swap held idle pages. Every heavy gate
there waited. Separately, the governor resumed a worker after its errand was closed (P-0179).

### What changed

- `bin/fleet/room.py`: a swap line past its limit counts only with under 15 % or under 4 GB of memory available, or
  256 or more swap pages a second. The hold and the chill use the same rule, so the chill now pauses a small machine
  with swap full and under 4 GB available.
- `bin/fleet/room_measure.py`: swap traffic from `pswpin` and `pswpout` in `/proc/vmstat`, over at least one second.
- `bin/fleet/chill.py` `forget`, called by `bin/agents/eindri-control.sh exit`: a closed errand leaves the paused
  list and its stopped processes are killed.

### Test

`bash bin/fleet/tests/test_room_governor.sh` and `bash tests/test_eindri_exit_worktree.sh`. They cover a real close:
`forget` with the errand id and its worktree, and the exit calling it before the pane closes.
