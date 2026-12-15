#!/usr/bin/env bash
# fleet-placement — an errand the governor holds starts on the machine with the most measured room (plan 419 part 7).
fleet_placement_check() { bash "$ROOT/bin/fleet/tests/test_fleet_placement.sh" && bash "$ROOT/bin/fleet/tests/test_room_governor.sh"; }
gate fleet-placement "a held errand is placed on the roomiest machine by cores, memory and heat; all held waits in one line" fleet_placement_check
