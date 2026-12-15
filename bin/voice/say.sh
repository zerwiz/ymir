#!/usr/bin/env bash
# say.sh — an arm holder speaks to the Allfather through the one voice engine (plan 451 part 6).
#   say.sh "<words>" [--voice V] [--out FILE] [--seat NAME] [--room]
# Asks this seat's voice gate; the gate picks heimdall's card, then whynot, then the heart. Prints the WAV's path.
# hear.sh is its twin. Exit: 0 spoken · 1 no engine could answer · 2 usage.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'say.sh — an arm holder speaks to the Allfather through the one voice engine (plan 451 part 6).'; exit 0 ;; esac; fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -gt 0 ] || { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
exec "${YMIR_VOICE_PYTHON:-python3}" "$HERE/arm_voice.py" say "$@"
