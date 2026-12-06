#!/usr/bin/env bash
# voice-door-order
gate voice-door-order "the voice door's ear and tongue are settings with neutral defaults, and the engine stops before it is raised (judge items 1, 2, 5 on PR 1014)" \
               bash "$ROOT/bin/voice/tests/test_voice_door_dry_order.sh"
