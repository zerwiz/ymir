#!/usr/bin/env bash
# update-loop-pin-road — the loop moves the pin every unit runs from (2026-12-12). On the heart it drove the old
# road (`release-flip.sh` → `~/ymir-current`), a proven flip moved nothing, and the pin was moved by hand.
gate update-loop-pin-road "a seat whose pin links into release.sh's releases stages, flips and rolls back through release.sh, holds while the desk is in a call, and an old-road seat keeps release-build/release-flip" \
     bash "$ROOT/bin/engine/tests/test_update_loop_pin_road.sh"
