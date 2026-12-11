#!/usr/bin/env bash
# canary.sh — the shim to the fleet canary (plan 392): once | probes | run
# card:
#   id: fleet-canary
#   does: prove every link of the fleet's road and name the first broken one
#   when: is the fleet working end to end; check the arm, bridge and honcho; run the canary
#   run: bin/canary/canary.sh once --no-deliver --quiet-alert
#   effect: write, network
#   test: .agents/tests/canary.test.sh
# end card
exec python3 -I "$(dirname "${BASH_SOURCE[0]}")/canary.py" "$@"
