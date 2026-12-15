#!/usr/bin/env bash
# lane-hold — a capped model lane holds the errand instead of killing it (plan 437, P-0005):
# lane state, first-refusal recording, state/held/<id>, one wake and release when a lane opens.
gate lane-hold "a capped model lane holds the errand, records its reset time, and releases it when a lane opens" \
     bash "$ROOT/bin/agents/tests/test_lane_hold.sh"
