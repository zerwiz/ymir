#!/usr/bin/env bash
# door-token.sh — the record doors' tokens, one per seat: issue, rotate, revoke, list, emit (plan 194).
exec python3 "$(dirname "$(readlink -f "$0")")/door_ward.py" "$@"
