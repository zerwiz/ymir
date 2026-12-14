#!/usr/bin/env bash
# new-door-guard.sh — a new bin/ script must name its caller (plan 416 §4, the gate at birth).
#
#   new-door-guard.sh [check] [--repo DIR]     judge the scripts this branch adds against origin/main
#
# A door nobody calls is believed to work and rots. The judging is bin/ward/usage-census.sh new.
set -uo pipefail
case "${1-}" in -h|--help) sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_t="$(python3 -I "$HERE/target.py" "$(CDPATH='' cd "$HERE/../../.." && pwd)" "$@")" || exit 2
ROOT=""; eval "$_t"
exec bash "$HERE/../../ward/usage-census.sh" new --repo "$ROOT" --base "${YMIR_GUARD_BASE:-origin/main}"
