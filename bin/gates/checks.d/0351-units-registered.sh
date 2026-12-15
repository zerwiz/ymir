#!/usr/bin/env bash
# units-registered — the units installed by their own writers stay on a register row (plan 435; P-0151).
gate units-registered "a unit installed but absent from config/units.yaml is the stray the register must name" \
     bash "$ROOT/bin/engine/tests/test_units_registered_named.sh"
