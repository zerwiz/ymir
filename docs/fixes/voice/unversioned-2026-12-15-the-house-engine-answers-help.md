## voice · unversioned · 2026-12-15 — the house engine answers --help

PR 1261's `whole-tree` gate was red on `bin-help`: the new `bin/voice/house-engine.py` did not answer `--help`, and
every script under `bin/` must. The heart stamped it with `bin/gates/help-line.py --write`, so `--help` prints the
file's first line and exits before anything loads. The branch was also caught up with main (a clean merge).

Test: `python3 bin/gates/help-line.py --check` → 877 judged, 0 lacking.
