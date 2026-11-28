#!/usr/bin/env bash
# machine-profile.sh — a body reads its OWN card (wave C, the persona loader).
#
# Every machine carries its setup in the hoard: `hodd/data/knows/<seat>.md`
# (OS · silicon · roles · services · limits · ward) + its row in
# `hodd/data/machines.md`. A body calls this BEFORE it acts on a seat, so it
# never improvises a machine it does not know.
#
# Usage:
#   machine-profile.sh                  # THIS machine's card (by hostname)
#   machine-profile.sh --seat <name>   # any seat's card by name
#   machine-profile.sh --seats         # the roster of known cards
# Env: BROKK_HOME (default the private home), BROKK_ROOT_OVERRIDE
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'machine-profile.sh — a body reads its OWN card (wave C, the persona loader).'; exit 0 ;; esac; fi
set -u
# The ONE resolver (Rule 07): env -> the recorded choice -> the one default.
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _yc in "${ROOT:-}/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/hoard-lib.sh"; do
    [ -n "$_yc" ] && [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yc
fi
if [ -z "${YMIR_HOME:-}" ] && command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
HOME_ROOT="${BROKK_HOME:-${YMIR_HOME}}"
KNOWS="$HOME_ROOT/hodd/data/knows"
MACHINES="$HOME_ROOT/hodd/data/machines.md"

seat_of_host() {
  # The seat IS this machine's name, normalised: the home keeps one card per host under
  # hodd/data/knows/<host>.md, so a fleet of any size works without a table of names here
  # (RULES/04: the repository does not spell the operator's machines; RULES/25: probe).
  local h
  h="$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')"
  [ -n "$h" ] && printf '%s\n' "$h"
}

case "${1-}" in
  --seats) ls "$KNOWS" 2>/dev/null | sed 's/.md$//' || echo "no knows shelf at $KNOWS" ;;
  --seat)
    [ -n "${2-}" ] || { echo "error: --seat <name>" >&2; exit 2; }
    f="$KNOWS/${2}.md"
    [ -f "$f" ] || { echo "error: no card for '$2' ($f)" >&2; exit 1; }
    cat "$f" ;;
  *) s="$(seat_of_host)"
     if [ -n "$s" ] && [ -f "$KNOWS/$s.md" ]; then cat "$KNOWS/$s.md"; else
       echo "machine-profile[1]{seat,card}:"
       echo "  \"${s:-unknown}\",\"$KNOWS/${s:-}.md\""
     fi ;;
esac