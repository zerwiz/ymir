#!/usr/bin/env bash
# card:
#   id: plan-440-outbound
#   does: gate P-0124/P-0142/P-0161 — branch-guard outbound checks and no bare git add -A
#   when: CI; plan 440 proof
#   run: bin/gates/checks.d/9355-plan-440-outbound.sh
#   effect: read
# end card
# plan-440-outbound — P-0124/P-0142/P-0161 (plan 440 item 2): outbound content is gated at the push.
gate plan-440-outbound "branch-guard judges outbound content and no rescue script sweeps git add -A" \
  bash -c '
    bash "$1/bin/gates/tests/test_branch_guard_outbound.sh" || exit 1
    bash "$1/bin/gates/tests/test_add_all_guard.sh" || exit 1
  ' _ "$ROOT"
