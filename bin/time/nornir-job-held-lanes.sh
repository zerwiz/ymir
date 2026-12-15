#!/usr/bin/env bash
# nornir-job-held-lanes.sh — start held errands again when their model lane opens (plan 437).
#
# Runs `bin/agents/lane-hold.sh release`: every file in <home>/state/held/<id>
# is read, its lane is asked of bin/model/catalog.sh, and the errand is started
# again with the exact argv it was held with once the lane can take it. An
# errand whose lane is still capped stays held; one that starts is removed.
# A clean queue is silent. Exit: 0 every held errand's lane still blocked or
# released · 1 a release attempt failed (the held record is kept).
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-held-lanes.sh — start held errands again when their model lane opens (plan 437).'; exit 0 ;; esac; fi
set -u
HERE="$(dirname "${BASH_SOURCE[0]}")"; ROOT="$(readlink -f "$HERE/../..")"
DOOR="$ROOT/bin/agents/lane-hold.sh"
[ -x "$DOOR" ] || { printf 'nornir-job-held-lanes: the door is missing at %s\n' "$DOOR" >&2; exit 1; }
out="$(timeout 240 bash "$DOOR" release 2>&1)"; rc=$?
case "$rc" in
  0) printf '%s\n' "$out" | grep -q '"started"' && printf '%s\n' "$out"; exit 0 ;;
  *) printf '%s\n' "$out" >&2; exit 1 ;;
esac
