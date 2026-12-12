#!/usr/bin/env bash
# pin-door-stable — the pin door refuses a dirty pin, rolls back an unsettled update, records last-good.
gate pin-door-stable "the pin door refuses a dirty pin, rolls back an unsettled update and records last-good" \
     bash "$ROOT/bin/engine/tests/test_runtime_deploy_stable.sh"
gate pin-door-arm-first "the pin door restarts the arm first and judges a unit only once it has settled" \
     bash "$ROOT/bin/engine/tests/test_runtime_deploy_arm_first.sh"
