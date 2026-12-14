#!/usr/bin/env bash
# headset.sh — is a Bluetooth headset stuck in headset mode, and who holds its mic (plan 353).
# card:
#   id: headset-profile
#   does: say when a Bluetooth headset sits in headset mode with no call, who holds its mic, and put it back
#   when: headset sounds flat; bluetooth headset mode; phone call sound
#   run: bin/voice/headset.sh check
#   effect: write
#   reason: mic-check judges a mic's level; nothing read the card's profile before plan 353
# end card
#
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'headset.sh check|fix — is a Bluetooth headset stuck in headset mode, and who holds its mic.'; exit 0 ;; esac; fi
#
#   headset.sh check   one line; exit 0 healthy (or no Bluetooth headset here) · 1 stuck or no music profile
#   headset.sh fix     switch back to A2DP, only when no call holds the desk and nothing records
# Exit: 0 · 1 · 2 usage
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IN_CALL="${YMIR_IN_CALL:-$HERE/../desk/in-call.sh}"
action="${1:-check}"
case "$action" in check|fix) ;; *) printf 'usage: headset.sh check|fix\n' >&2; exit 2 ;; esac

command -v pactl >/dev/null 2>&1 || { echo "headset: no sound server tool on this machine — skipped"; exit 0; }
# one row per Bluetooth card: name <TAB> active profile <TAB> has-a2dp
cards="$(pactl list cards 2>/dev/null | awk '
  function out() { if (name ~ /^bluez_card/) printf "%s\t%s\t%d\n", name, active, a2dp }
  /^Card #/ { out(); name=""; active=""; a2dp=0 }
  /^[[:space:]]*Name: / { name=$2 }
  /^[[:space:]]*a2dp[-_]sink/ { a2dp=1 }
  /^[[:space:]]*Active Profile: / { active=$3 }
  END { out() }')"
[ -n "$cards" ] || { echo "headset: no Bluetooth headset here"; exit 0; }
if [ -x "$IN_CALL" ] && [ -n "$("$IN_CALL" holder 2>/dev/null)" ]; then
  echo "headset: a call holds the desk — headset mode is expected"; exit 0
fi
holders() { pactl list source-outputs 2>/dev/null | sed -n 's/.*application\.name = "\(.*\)"/\1/p' | sort -u | paste -sd, -; }

rc=0
while IFS=$'\t' read -r name active a2dp; do
  if [ "$a2dp" = 0 ]; then
    echo "headset: $name offers no A2DP profile — BlueZ holds a stale cache: remove /var/lib/bluetooth/<adapter>/cache/<headset> and restart bluetooth (needs sudo)"
    rc=1; continue
  fi
  case "$active" in
    headset*|handsfree*)
      who="$(holders)"
      if [ "$action" = fix ] && [ -z "$who" ]; then
        if pactl set-card-profile "$name" a2dp-sink >/dev/null 2>&1; then
          echo "headset: $name is back on A2DP"
        else
          echo "headset: $name would not switch to A2DP"; rc=1
        fi
      else
        echo "headset: $name is in headset mode with no call; its mic is held by ${who:-nothing (run: bin/voice/headset.sh fix)}"
        rc=1
      fi ;;
    *) echo "headset: $name plays on $active" ;;
  esac
done <<<"$cards"
exit "$rc"
