#!/usr/bin/env bash
# snotra-audio-ladder.sh — the meeting's sound gets smaller AFTER its words are safe.
#
#   snotra-audio-ladder.sh plan   <meeting-dir>                   what would shrink, and by how much
#   snotra-audio-ladder.sh apply  <meeting-dir> [--offload DIR]   verify → compress → strip → report
#   snotra-audio-ladder.sh status <meeting-dir>                   the sizes now
#
# THE ORDER IS THE LAW: verify the harvest → require a non-empty transcript → compress the audio to
# Opus 16 kbps mono → drop the duplicated `pcm` from the capture log (timing and speakerIndex stay) →
# offload if a cold shelf is given. No transcript, no shrinking. Nothing here deletes text.
#
# Exit: 0 ok · 1 refused (no transcript, failed verification, duration moved) · 2 usage
set -euo pipefail
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)/bin/gates/loud-stop.sh" "snotra-audio-ladder.sh" snotra  # plan 389: a stop says where
ROOT="$(d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; s="$d"; while [ "$d" != / ] && { [ ! -d "$d/RULES" ] || [ ! -d "$d/.agents" ]; }; do d="$(dirname "$d")"; done; { [ -d "$d/RULES" ] && [ -d "$d/.agents" ]; } || d="$s"; printf '%s' "$d")"
case "${1-}" in
  -h|--help|"") sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
exec python3 "$ROOT/systems/snotra/services/ear/snotra-audio-ladder.py" "$@"
