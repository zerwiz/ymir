#!/usr/bin/env bash
# job.sh — a job shared between machines: pieces, holders, checked artifacts, stalls (plan 386).
# The verbs and the artifact kinds are in the header of job.py. Pieces live in the claims ledger; no new store.

# card:
#   id: shared-job
#   does: split a job between machines, hand pieces over by checked artifact, and report what is stuck
#   when: split work between machines; produce on one machine and consume on another; is the shared job stuck; hand over a render
#   run: bin/fleet/job.sh show
#   effect: read, write, network
#   test: bin/fleet/tests/test_job.sh
# end card
exec python3 "$(dirname "${BASH_SOURCE[0]}")/job.py" "$@"
