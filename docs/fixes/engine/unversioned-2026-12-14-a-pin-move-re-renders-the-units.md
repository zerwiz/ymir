## engine · unversioned · 2026-12-14 — a pin move re-renders the units

### Why
The update loop moves the pin with `release.sh flip` alone. A release that changed a unit left the seat running the
old definition until somebody ran `units.sh write` by hand. On one seat five units stayed `failed` that way.

### What changed
`release.sh flip` now runs the new release's `bin/engine/units.sh write --no-restart` before it restarts services.
It runs only when the running pin is the release just flipped to. A failing write is printed and the flip stands.
`YMIR_RELEASE_UNITS=off` holds it. Plan 417 §3.11.

### Files
- `bin/engine/release.sh`
- `bin/engine/tests/test_flip_renders_units.sh`

## CHANGE LOG

- 2026-12-14 — Eindri plans-410-425: written for plan 417 §3.11. The new test fails 4 of 7 on the previous code.
