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
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/delivery-queue.py" "$@"
