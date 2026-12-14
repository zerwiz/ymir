#!/usr/bin/env bash
# nornir-job-alarm-route.sh — an alarm nobody acted on in an hour becomes a register row the arm holder owns.
# The heart runs it (the Runes and the register are shared, so one clock is enough). One pass: bin/ward/alarms.py route.
# Exit: 0 nothing due or all filed · 1 a group could not be filed.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
case "${1:-}" in -h|--help) sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
exec python3 "$ROOT/bin/ward/alarms.py" route "$@"
