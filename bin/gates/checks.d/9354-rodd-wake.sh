#!/usr/bin/env bash
# rodd-wake — a new line in an arm's room wakes Rödd's seat.
gate rodd-wake "a new line in an arm's room wakes Rödd's seat, and a woken turn cannot act" \
               bash "$ROOT/bin/voice/tests/test_rodd_wake.sh"
