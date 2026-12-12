#!/usr/bin/env bash
# merge-guard.sh — the arm holder alone merges; a worker never merges its own PR (RULES/08, plan 354).
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'merge-guard.sh — the arm holder alone merges; a worker never merges its own PR (RULES/08, plan 354).'; exit 0 ;; esac; fi
set -u
_mg_state=""; . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir _mg_state
LEASE="${RODD_ARM_LEASE:-${_mg_state:-/nonexistent}/.arm.lease}"
ARM_HELD=0
if [ -r "$LEASE" ]; then
  pid=$(sed -n 's/.*pid=\([^ ]*\).*/\1/p' "$LEASE" | head -1)
  st=$(sed -n 's/.*starttime=\([^ ]*\).*/\1/p' "$LEASE" | head -1)
  if [ -n "$pid" ] && [ -d "/proc/$pid" ]; then
    live_st=$(sed -n 's/.*starttime[[:space:]]*:[[:space:]]*//p' "/proc/$pid/stat" 2>/dev/null | head -1)
    [ "$live_st" = "$st" ] && ARM_HELD=1
  fi
fi
if [ "${YMIR_MERGE_REQUEST:-0}" = "1" ] && [ "$ARM_HELD" != 1 ]; then
  printf 'merge-guard: REFUSED — a merge is the arm holder'"'"'s act, and this seat does not hold the arm (plan 354).\n' >&2
  printf 'help: the arm holder merges (bin/voice/rodd-arm.sh who); a worker asks it through the room\n' >&2
  exit 1
fi
exit 0
