#!/usr/bin/env bash
# voice-identity.sh — the voice record by hand: who the house knows by voice, enrol, confirm, forget (plan 450).
# card:
#   id: voice-identity
#   does: list, teach, rename, calibrate and forget the people the house knows by voice; say who a recording is
#   when: teach Vár my voice; forget a voice; who is this voice; who does the house know by voice; voice profile; speaker
#   run: bin/voice/voice-identity.sh status
#   effect: read, write
#   test: bin/voice/tests/test_voice_identity.py
#   markers: 0 failed
#   reason: no door held the voice record; the voice tools reach it, a person at a terminal could not
# end card
#
# A voice print is a vector of 256 numbers, never a recording. It is kept only for a person who agreed, in
# $YMIR_HOME/state/voice/identity/ (0600), and `forget` deletes it. The sound you pass to `enrol` is read, printed and
# dropped; nothing of it is written.
#
# Usage:
#   voice-identity.sh status                          the engine, the record's place, and who is in it
#   voice-identity.sh list                            the people (ids, names, how learned; never a print)
#   voice-identity.sh enrol <id> <name> <wav>... --consent "<how they agreed>"
#   voice-identity.sh confirm <id> <wav>... --consent "<how>"     add more of their voice
#   voice-identity.sh identify <wav>                  who is it? (unknown is an answer; a name is never guessed)
#   voice-identity.sh rename <id> <new name>
#   voice-identity.sh forget <id>                     revoke: they are refused by name from the next turn
#   voice-identity.sh calibrate <id> <dir of wavs of OTHER people>   raise the accept bar above the loudest stranger
#   voice-identity.sh export > bundle.json | import <bundle.json>    move the record between seats
#   voice-identity.sh notice                          the sentence to say to a room before listening
#   voice-identity.sh wipe-live                       delete the live room and every print in it now
#   voice-identity.sh proof <dir> [--real <wav>]      measure speech/background, speakers, a 3-person meeting
# Exit: 0 done · 1 refused (the reason is printed) · 2 usage.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'voice-identity.sh — the voice record by hand: who the house knows by voice, enrol, confirm, forget (plan 450).'; exit 0 ;; esac; fi
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV="${YMIR_VOICE_VENV:-$HOME/venvs/s2s}"
PY=python3
if [ -x "$VENV/bin/python" ] && "$VENV/bin/python" -c 'import onnxruntime, numpy' 2>/dev/null; then PY="$VENV/bin/python"; fi
cmd="${1-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  status)
    printf 'voice_identity[1]{engine_python,record,people}:\n'
    n="$("$PY" "$HERE/voice_identity.py" list 2>/dev/null | "$PY" -c 'import json,sys; print(len(json.load(sys.stdin)))' 2>/dev/null || echo "?")"
    printf '  "%s","%s","%s"\n' "$(basename "$(dirname "$(dirname "$PY")")" 2>/dev/null || echo system)" "$("$PY" "$HERE/voice_identity.py" path 2>/dev/null)" "$n"
    "$PY" "$HERE/ear_print.py" path | sed 's/^/speaker network: /'
    ;;
  list|enrol|confirm|identify|rename|forget|calibrate|export|import|path)
    exec "$PY" "$HERE/voice_identity.py" "$cmd" "$@" ;;
  notice) "$PY" -c "import sys; sys.path.insert(0,'$HERE'); import voice_tap; print(voice_tap.NOTICE)" ;;
  wipe-live) exec "$PY" "$HERE/voice_tap.py" wipe ;;
  proof) exec "$PY" "$HERE/identity-proof.py" all "$@" ;;
  ""|-h|--help|help) sed -n '/^# Usage:/,/^# Exit:/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) printf 'voice-identity.sh: unknown verb %s\n' "$cmd" >&2; exit 2 ;;
esac
