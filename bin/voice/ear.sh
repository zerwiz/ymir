#!/usr/bin/env bash
# ear.sh — turn a recording into words, with whichever engine this machine has.
#
# WHY (the Allfather, 2026-11-13): a voice note arrived and the house was deaf. `voice-door.sh status` said
# "engine ABSENT" because it looked for a whisper BINARY, and this seat has none — it has python. A door that
# only knows one road reports a capability absent while the machine can already do the work.
#
# Two roads, probed in order, and the one that answers is named:
#   1 · whisper-cli (whisper.cpp) — the fast local binary, when a seat has it;
#   2 · faster-whisper in python — installed with `python3 -m pip install --user faster-whisper` and pinned
#       with `av==13.1.0` (pyav 19 dropped `metadata_errors`, which faster-whisper still passes).
#
# Usage: ear.sh <audio-file> [--model base|small|small.en|medium|<path to a ggml .bin>] [--language xx] [--cpu] [--json]
#   --json      one JSON object on stdout on either road: {"engine","model","language","text"}; a caller (Bilskirnir's
#               composer dictation, plan 259 §15.9 track D) reads the words without parsing a table.
#   --language  a two-letter hint; an English-only (.en) model ignores it, as it can hear only English.
#   --cpu       keep whisper-cli off the GPU (-ng), for a seat whose card is lent to the rail.
# Exit: 0 words printed · 1 no engine (named) · 2 usage · 3 the file has NO AUDIO (measured, not guessed).
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'ear.sh — turn a recording into words, with whichever engine this machine has.'; exit 0 ;; esac; fi
set -uo pipefail
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SELF_DIR/../.." && pwd)"
FILE="${1-}"; shift || true
MODEL="base"; JSON=0; LANG_HINT=""; CPU=0
while [ $# -gt 0 ]; do case "$1" in
  --model) MODEL="${2:-base}"; shift 2;;
  --language|--lang) LANG_HINT="${2-}"; shift 2;;
  --cpu) CPU=1; shift;;
  --json) JSON=1; shift;;
  *) shift;;
esac; done
[ -n "$FILE" ] && [ -r "$FILE" ] || { printf 'usage: ear.sh <audio-file> [--model base|small|medium|<ggml .bin>] [--language xx] [--cpu] [--json]\n' >&2; exit 2; }
# a hint is two lowercase letters or nothing: it reaches a command line
case "$LANG_HINT" in [a-z][a-z]) ;; *) LANG_HINT="" ;; esac
# --model is a name (ggml-<name>.bin in the models folder) or a path to the .bin itself
case "$MODEL" in
  */*) MODEL_PATH="$MODEL"; MODEL="$(basename "$MODEL" .bin)"; MODEL="${MODEL#ggml-}" ;;
  *) MODEL_PATH="${HOME}/whisper.cpp/models/ggml-${MODEL}.bin" ;;
esac
case "$MODEL" in *.en) LANG_HINT="" ;; esac  # an English-only model hears only English

# THE HOUSE'S NAMES: both roads are told the words, and what they write is put back (bin/voice/house_names.py)
NAMES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/house_names.py"
HOTWORDS="$(python3 "$NAMES" hotwords 2>/dev/null || true)"

# say the words: a table, or one JSON object with --json (python's json escapes what a table cannot)
speak() {  # engine model language text
  if [ "$JSON" = 1 ]; then
    python3 -c 'import json,sys; print(json.dumps({"engine":sys.argv[1],"model":sys.argv[2],"language":sys.argv[3],"text":sys.argv[4]}))' "$@"
  else
    printf 'ear[3]{engine,model,text}:\n  "%s","%s","%s"\n' "$1" "$2" "$4"
  fi
}

# road 1 · the binary
BIN="${SNOTRA_WHISPER_BIN:-$(command -v whisper-cli 2>/dev/null || true)}"
MODEL_FILE="${SNOTRA_WHISPER_MODEL:-$MODEL_PATH}"
if [ -n "$BIN" ] && [ -x "$BIN" ] && [ -f "$MODEL_FILE" ]; then
  args=(-m "$MODEL_FILE" -f "$FILE" -nt -np)
  [ -n "$LANG_HINT" ] && args+=(-l "$LANG_HINT")
  [ "$CPU" = 1 ] && args+=(-ng)
  [ -z "$HOTWORDS" ] || args+=(--prompt "$HOTWORDS")
  out="$("$BIN" "${args[@]}" 2>/dev/null | sed '/^\[/d' | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//')"
  [ -z "$HOTWORDS" ] || out="$(python3 "$NAMES" heard "$out")"
  [ -n "${out// /}" ] && { speak "whisper-cli" "$MODEL" "${LANG_HINT:-auto}" "$out"; exit 0; }
fi

# road 2 · python
if python3 -c "import faster_whisper" 2>/dev/null; then
  python3 - "$FILE" "$MODEL" "$JSON" "$LANG_HINT" "$NAMES" <<'PY'
import os, sys
sys.path.insert(0, os.path.dirname(sys.argv[5]))
import house_names
path, model, as_json, hint = sys.argv[1], sys.argv[2], sys.argv[3] == '1', sys.argv[4] or None
import numpy as np
from faster_whisper import WhisperModel
from faster_whisper.audio import decode_audio
a = decode_audio(path, sampling_rate=16000)
rms = float(np.sqrt(np.mean(a**2))) if a.size else 0.0
if rms == 0.0:
    print("ear[1]{engine,verdict}:\n  \"faster-whisper\",\"NO AUDIO — the file decodes to silence (rms 0), so there is nothing to hear\"")
    raise SystemExit(3)
m = WhisperModel(model, device="cpu", compute_type="int8")
segs, info = m.transcribe(a, vad_filter=True, beam_size=5, language=hint, hotwords=house_names.hotwords())
text = house_names.heard(" ".join(s.text.strip() for s in segs).strip())
if as_json:
    import json; print(json.dumps({"engine":"faster-whisper","model":model,"language":info.language,"duration":info.duration,"text":text}))
else:
    print(f'ear[4]{{engine,model,language,text}}:\n  "faster-whisper","{model}","{info.language}","{text}"')
PY
  exit $?
fi

printf 'ear[1]{verdict,remedy}:\n  "no engine","install one: whisper-cli with a model, or python3 -m pip install --user faster-whisper (av==13.1.0)"\n' >&2
exit 1
