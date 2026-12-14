#!/usr/bin/env bash
# delivery-queue.sh — every open PR in the fleet, and every stranded branch with a recommendation (plan 391).
# card:
#   id: delivery-queue-door
#   does: the shell door to the delivery keeper's PR queue and stale-branch report
#   when: open pull requests across repos; stale branches with a recommendation
#   run: bin/forge/delivery-queue.sh prs
#   effect: read, network
#   test: bin/forge/tests/test_delivery_queue.sh
# end card
#   delivery-queue.sh prs [--json] · branches [--repo <path>] [--days N] [--json] · --help
set -u
# the PR road speaks to the forge that holds the repository (Forgejo or GitHub)
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/forge-lib.sh" 2>/dev/null || true
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/delivery-queue.py" "$@"
