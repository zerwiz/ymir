#!/usr/bin/env bash
# flip-settle — a flip's exit list (plan 435): a process or unit that keeps the release the flip replaced
# is restarted from the new pin, and anything outside the register makes the flip red instead of quiet.
flip_settle_check() {
  bash "$ROOT/bin/engine/tests/test_flip_settle.sh" &&
  bash "$ROOT/bin/engine/tests/test_runtime_candidate.sh"
}
gate flip-settle "a registered service and a scheduler loop are restarted onto the new pin, a desktop window is a skip, and a process outside the register makes the flip red" flip_settle_check
