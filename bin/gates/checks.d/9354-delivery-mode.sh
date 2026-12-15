#!/usr/bin/env bash
# card:
#   id: delivery-mode-gate
#   does: the delivery mode and registry owner are enforced on push and PR
#   when: gate run
#   run: bin/agents/tests/test_delivery_mode.sh
#   effect: read
# end card
# delivery-mode — a report-only errand never pushes or opens a PR, and a worker ships only to the registry's repos (plan 441, P-0175).
gate delivery-mode "the delivery mode is enforced by git and gh, and the remote owner is registered" \
     bash "$ROOT/bin/agents/tests/test_delivery_mode.sh"
