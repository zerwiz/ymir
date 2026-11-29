#!/usr/bin/env bash
# hands-road — the userspace road raises, names each seat's road, and a missing one is red (plan 393).
gate hands-road "the hand's road is raised and named, and a declared seat with no road is red" \
     bash "$ROOT/bin/fleet/tests/test_hand_road.sh"
