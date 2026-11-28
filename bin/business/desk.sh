#!/usr/bin/env bash
# desk.sh — the business desk: the business hall on the heart, its own Telegram bot, its mail, its walls.
#   bin/business/desk.sh status | render | walls | telegram | hall | mail-test | install | door [--print]
set -u
case "${1-}" in -v|-V|--version) printf '1.0.0\n'; exit 0 ;; esac
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/desk.py" "$@"
