## vault · unversioned · 2026-12-14 — a tracked file missing on a seat comes back

### Why
70 tracked files went missing from one seat's home and stayed missing (P-0154). Three things removed them: the
canary's cleanup removed errand folders, the home-shape migrations moved shelves, and `learn-home` then retired the
cards whose sources had gone. A seat cannot ship a removal, and the home door silently left it out of a ship, so
nothing ever healed.

- The door's refresh now restores any tracked file missing on a seat, names it, and logs it with its time in the
  door's `restored.log`. Whatever a move created stays.
- Migrations 0007 and 0026 defer on a seat; the heart moves the home.
- `learn-home` retires nothing on a seat.

The canary's cleanup is fixed in its own repository.

### Files
- `ymir/homedoor/client.py`
- `ymir/homedoor/cli.py`
- `.agents/migrations/0007-one-word-three-meanings.sh`
- `.agents/migrations/0026-life-and-state-out-of-hodd.sh`
- `systems/skirnir/services/learn-home.sh`
- `tests/core/test_homedoor.py`
- `systems/skirnir/tests/test_learn_home_ship.sh`
- `bin/engine/tests/test_seat_keeps_home_shelves.sh`
