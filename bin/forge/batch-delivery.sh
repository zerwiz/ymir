#!/usr/bin/env bash
# batch-delivery.sh — one batch per repository: gather, build once, trial on every machine, then one PR (plan 391).
#
#   bin/forge/batch-delivery.sh run [--dry-run]      the batch of the two daily runs
#   bin/forge/batch-delivery.sh urgent [--dry-run]   priority-1 fixes onto the machines; never a PR
#   bin/forge/batch-delivery.sh mark <errand> security|data · unmark <errand> · status
#
# The logic is bin/forge/batch_delivery.py. It never merges: the merge door does, after the reviewer's APPROVE.
# It enables no timer. Config: $YMIR_HOME/config/batch-delivery.json (config/batch-delivery.json.example).

# card:
#   id: batch-delivery
#   does: gather finished branches into one batch per repository, trial every app on every machine, open one PR
#   when: batched delivery; twice-a-day batch; urgent security fix onto the machines; trial install on the fleet
#   run: bin/forge/batch-delivery.sh run --dry-run
#   effect: write, network, operator
#   test: .agents/tests/batch-delivery.test.sh
#   reason: gather.sh merges one repository and opens its PR; this walks every repository and holds each PR until the trial is green on every machine
# end card
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help|"") sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac; fi
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/batch_delivery.py" "$@"
