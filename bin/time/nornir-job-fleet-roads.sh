#!/usr/bin/env bash
# nornir-job-fleet-roads.sh — the timed fleet measurement, and the alarm beyond the digest (plan 393 P1, section 6).
#
# `bin/fleet/fleet-status.sh` records which road answered for every declared seat. Until now it ran only when a person
# asked, so the digest line could be days old, and a declared seat with no road was red in a table nobody opened.
# This row measures on a clock and, when a declared seat has no road, tells the arm holder ONCE per distinct fault
# (the same red line is not repeated until it changes or clears). A healthy fleet is silent.
#
# card:
#   id: fleet-roads-job
#   does: measure the fleet roads on a clock and tell the arm once when a declared seat has no road
#   when: a seat has no road; the fleet road alarm; timed fleet measurement
#   run: bin/time/nornir-job-fleet-roads.sh
#   effect: read, write, network
#   test: bin/fleet/tests/test_roads_job.sh
#   reason: fleet-status.sh measures only when asked; this is its clock and its one-time alarm to the arm
# end card
#
# Exit: 0 every declared seat has a road, or nothing could be measured · 3 a declared seat has no road (the arm was
#       told, once) · 1 the measurement door failed.
# Env: YMIR_FLEET_ROADS_FILE (the record) · YMIR_ROADS_JOB_STATE (the shelf for the told-once marker)
#      YMIR_ROADS_JOB_TELL (the door that tells the arm; default bin/voice/rodd-arm.sh)
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-fleet-roads.sh — measure the fleet roads on a clock and tell the arm once when a declared seat has no road'; exit 0 ;; esac; fi
set -u
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
ROOT="$(dirname "$(dirname "$HERE")")"
[ -r "$ROOT/bin/vault/hoard-lib.sh" ] && . "$ROOT/bin/vault/hoard-lib.sh"
STATE=""; command -v hoard_state_dir >/dev/null 2>&1 && hoard_state_dir STATE 2>/dev/null
[ -n "$STATE" ] || STATE="$ROOT/state"
RECORD="${YMIR_FLEET_ROADS_FILE:-$STATE/fleet-roads.json}"
SHELF="${YMIR_ROADS_JOB_STATE:-$STATE}"
MARK="$SHELF/fleet-roads.told"
TELL="${YMIR_ROADS_JOB_TELL:-$ROOT/bin/voice/rodd-arm.sh}"
mkdir -p "$SHELF" 2>/dev/null || true

timeout 120 bash "$ROOT/bin/fleet/fleet-status.sh" >/dev/null 2>&1 || { printf 'fleet-roads-job: the measurement failed\n' >&2; exit 1; }
[ -r "$RECORD" ] || { printf 'fleet-roads-job: no record was written\n' >&2; exit 1; }
line="$(python3 "$ROOT/bin/fleet/roads_record.py" alarm "$RECORD" 2>/dev/null | head -1)"
if [ -z "$line" ]; then rm -f "$MARK"; exit 0; fi
# the age in the line changes every run; the fault is the seats named, so that is what is compared
fault="$(printf '%s' "$line" | sed 's/ · measured .*//')"
told="$(cat "$MARK" 2>/dev/null || true)"
if [ "$told" != "$fault" ]; then
  if bash "$TELL" tell --class report --from "fleet roads" "$line" >/dev/null 2>&1; then printf '%s' "$fault" > "$MARK"
  else printf 'fleet-roads-job: the arm could not be told: %s\n' "$line" >&2; fi
fi
printf '%s\n' "$line"
exit 3
