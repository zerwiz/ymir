#!/usr/bin/env bash
# nornir-job-fleet-jobs.sh — the fleet's shared-work tick (plan 386, phase 4): what this machine can run is measured
# card:
#   id: fleet-jobs-tick
#   does: refresh this machine's capability record and tell every stalled shared-job piece once
#   when: shared job stalled; machine record out of date; fleet job timer
#   run: bin/time/nornir-job-fleet-jobs.sh
#   effect: write, network
# end card
# again, and a stalled piece of a shared job is said once through fleet-tell.
# Row (every machine, every 15 minutes):   @every:15 bin/time/nornir-job-fleet-jobs.sh
# A failed half is named and the other half still runs; the exit is the worse of the two.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-fleet-jobs.sh — refresh this machine'"'"'s capability record and tell stalled shared-job pieces once (plan 386).'; exit 0 ;; esac; fi
HERE="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
rc=0
bash "$HERE/../fleet/machine-record.sh" write >/dev/null 2>&1 || { echo "fleet-jobs: the machine record could not be written (bin/fleet/machine-record.sh write)" >&2; rc=1; }
# The other seats' records: each seat writes only its own, so this one asks them (queue row 1.15).
seats="$(cd "$HERE/../.." && python3 -m ymir fleet collect 2>&1)" || { echo "fleet-jobs: a seat's record could not be read (ymir fleet collect): ${seats:0:400}" >&2; rc=1; }
out="$(bash "$HERE/../fleet/job.sh" stalls --tell 2>&1)" || { echo "fleet-jobs: job.sh stalls failed: ${out:0:200}" >&2; rc=1; }
printf '%s\n' "$out" | head -20
exit "$rc"
