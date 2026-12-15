#!/usr/bin/env bash
# card:
#   id: claude-attribution-gate
#   does: Claude seat settings verify dontAsk, Bash and attribution off
#   when: gate run
#   run: tests/test_claude_seat_attribution.sh
#   effect: read
# end card
# claude-attribution — every Claude seat verifies dontAsk, Bash allowed and AI attribution off (plan 441, P-0165/P-0181).
gate claude-attribution "the Claude seat settings are verified and never add AI attribution" \
     bash "$ROOT/tests/test_claude_seat_attribution.sh"
