#!/usr/bin/env bash
# card:
#   id: plan-440-ports
#   does: gate P-0026/P-0028 — an unnamed wide bind is HIGH, a declared one is a note
#   when: CI; plan 440 proof
#   run: bin/gates/checks.d/9379-plan-440-ports.sh
#   effect: read
# end card
# plan-440-ports — P-0026/P-0028 (plan 440 item 4): a new unnamed wide bind is a red ward.
gate plan-440-ports "an unnamed wide bind is HIGH, and a declared one is a note" \
  bash "$ROOT/bin/ward/tests/test_unnamed_wide_bind.sh"
