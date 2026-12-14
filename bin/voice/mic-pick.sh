#!/usr/bin/env bash
# mic-pick.sh — which microphone Ymir records from, so no Ymir app flips a Bluetooth headset into
# headset mode (plan 353). A recorder asks here and records from the answer, never from "the default".
# card:
#   id: mic-pick
#   does: print the microphone Ymir records from, never the Bluetooth headset while another mic exists
#   when: which mic; record from which microphone; headset mode
#   run: bin/voice/mic-pick.sh --why
#   effect: read
#   reason: no door chose or warded a microphone before plan 353
# end card
#
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'mic-pick.sh — print the microphone to record from (never the Bluetooth headset while another mic exists).'; exit 0 ;; esac; fi
# Usage: mic-pick.sh          print the input's name
#        mic-pick.sh --why    print "<name><TAB><reason>"
# Order: $YMIR_MIC, then `mic:` in $YMIR_HOME/config/voice.yaml (a node name; `auto` = choose), then the
# default input when it is not on Bluetooth, then the first input that is not on Bluetooth, then the
# Bluetooth one (the only mic there is).
# Exit: 0 answered · 3 no sound server or no input (a clean skip, RULES/25) · 2 usage.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
why=0
case "${1-}" in
  "") ;;
  --why) why=1 ;;
  *) printf 'error: unknown argument %s\nhelp: mic-pick.sh [--why]\n' "$1" >&2; exit 2 ;;
esac

answer() { if [ "$why" = 1 ]; then printf '%s\t%s\n' "$1" "$2"; else printf '%s\n' "$1"; fi; exit 0; }

configured() {
  local home="${YMIR_HOME:-}" file v
  if [ -z "$home" ] && [ -r "$HERE/../vault/hoard-lib.sh" ]; then
    home="$(. "$HERE/../vault/hoard-lib.sh" >/dev/null 2>&1; ymir_home_root out 2>/dev/null; printf %s "${out:-}")"
  fi
  file="${home:-/nonexistent}/config/voice.yaml"
  [ -r "$file" ] || return 0
  v="$(sed -n 's/^mic:[[:space:]]*//p' "$file" | head -1 | sed -E 's/[[:space:]]+#.*$//; s/^["'\'']//; s/["'\'']$//; s/[[:space:]]+$//')"
  [ "$v" = auto ] || printf '%s' "$v"
}

[ -n "${YMIR_MIC:-}" ] && answer "$YMIR_MIC" 'named by YMIR_MIC'
chosen="$(configured)"
[ -n "$chosen" ] && answer "$chosen" 'named in config/voice.yaml'

command -v pactl >/dev/null 2>&1 || { echo 'mic-pick: no sound server tool (pactl) on this machine — skipped' >&2; exit 3; }
inputs="$(pactl list short sources 2>/dev/null | awk -F'\t' '$2 != "" && $2 !~ /\.monitor$/ { print $2 }')"
[ -n "$inputs" ] || { echo 'mic-pick: the sound server knows no input — skipped' >&2; exit 3; }
default="$(pactl get-default-source 2>/dev/null)"
on_bluetooth() { case "$1" in bluez*) return 0 ;; esac; return 1; }

if printf '%s\n' "$inputs" | grep -qxF -- "$default" && ! on_bluetooth "$default"; then
  answer "$default" 'the default input, not on Bluetooth'
fi
while IFS= read -r src; do
  on_bluetooth "$src" || answer "$src" 'not on Bluetooth, so the headset stays in A2DP'
done <<<"$inputs"
answer "$(printf '%s\n' "$inputs" | head -1)" 'the only input is on Bluetooth'
