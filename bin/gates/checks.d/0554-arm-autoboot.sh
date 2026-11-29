#!/usr/bin/env bash
# arm-autoboot — the heart's arm comes back by itself, and is watched from outside.
#
# PLAN 392 step 1 — the unit stands on the heart only (a machine with no fleet is its own heart), the
# watcher everywhere else; a live lock or channel holder is never robbed; two bad checks, one message.
gate arm-autoboot "the heart's arm is seated by role, supervised, never robs a live holder, and is watched from outside" \
     bash "$ROOT/bin/seat/tests/test_arm_autoboot.sh"
