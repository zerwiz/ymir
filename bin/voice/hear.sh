#!/usr/bin/env bash
# hear.sh — an arm holder turns a recording into words through the one voice engine's ear (plan 451 part 6).
#   hear.sh <audio file>
# Streams it to this seat's voice gate; the words print on stdout. Needs the voice venv's websockets
# (YMIR_VOICE_VENV, default ~/venvs/s2s). Exit: 0 heard · 1 no engine could answer · 2 usage.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'hear.sh — an arm holder turns a recording into words through the one voice engine'"'"'s ear (plan 451 part 6).'; exit 0 ;; esac; fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -gt 0 ] || { sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
PY="${YMIR_VOICE_PYTHON:-}"
[ -n "$PY" ] || { PY="${YMIR_VOICE_VENV:-$HOME/venvs/s2s}/bin/python"; [ -x "$PY" ] || PY=python3; }
exec "$PY" "$HERE/arm_voice.py" hear "$@"
