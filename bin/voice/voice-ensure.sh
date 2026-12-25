#!/usr/bin/env bash
# voice-ensure.sh — ensure the voice engines: whisper.cpp (speech → text),
# piper (text → speech), and the detector weights the pipeline loads.
#
# Voice is a MACHINE property: the engines and their models live on the host /
# in the hoard, never in the code tree. This step ADOPTS an engine already here
# (never reinstalls it) and installs what is missing: whisper.cpp for the ear,
# piper for the voice, each on its own per-OS road, each with a model. Loud
# refusals (no python/pip, no network, no model) — never a silent skip.
#
# The DETECTOR is weights, not source. The Silero VAD ONNX file is fetched from a
# pinned upstream commit and checked against a pinned sha256 into the user's data
# folder (`<data root>/models/voice/`), never committed (plan 288 step 7, plan 287
# P4; RULES/04, 11). One library says where the weights live and what they must
# hash to — `bin/voice/voice-model-lib.sh` — and `bin/voice/ymir-vad.py` mirrors it.
#
# The speech→text engine is owned by systems/snotra/services/ear/snotra-ensure.sh (one whisper road), so
# this script DELEGATES that half rather than growing a second installer.
#
# Usage:
#   voice-ensure.sh status            # whisper + piper + the VAD weights + the face
#   voice-ensure.sh ensure [--install]
#   voice-ensure.sh install
#   voice-ensure.sh --version
#
# Env:
#   YMIR_PIPER_BIN         — explicit piper binary override
#   YMIR_PIPER_VOICE       — explicit .onnx voice override
#   YMIR_VOICES_DIR        — where piper voices live (default $YMIR_HOME/voices)
#   PIPER_VOICE_NAME       — voice to fetch (default en_US-lessac-medium)
#   YMIR_VOICE_MODELS_DIR  — where the DETECTOR weights live (default <data root>/models/voice)
#   YMIR_VAD_MODEL         — explicit detector file override
#   SNOTRA_*               — forwarded to snotra-ensure.sh for the whisper half
#
# Exit: 0 everything present, 1 something missing, 2 usage.
set -u

VERSION="1.1.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# This script lives in the VOICE shelf (bin/voice/, Rule 12/23), so it walks up two
# levels for the repo root and reaches its neighbours by shelf:
#   the whisper road   systems/snotra/services/ear/snotra-ensure.sh
#   the home resolver  bin/vault/hoard-lib.sh
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SNOTRA_ENSURE="$ROOT/systems/snotra/services/ear/snotra-ensure.sh"
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _yc in "$ROOT/bin/vault/hoard-lib.sh" "$SCRIPT_DIR/hoard-lib.sh"; do
    [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yc
fi
ymir_home_root YMIR_HOME
VOICES_DIR="${YMIR_VOICES_DIR:-$YMIR_HOME/voices}"
PIPER_VOICE_NAME="${PIPER_VOICE_NAME:-en_US-lessac-medium}"
PIPER_VOICE_BASE="${PIPER_VOICE_BASE:-https://huggingface.co/rhasspy/piper-voices/resolve/main}"
# WHERE THE DETECTOR WEIGHTS LIVE, and what they must hash to — one library, shared with the loader.
# shellcheck source=bin/voice/voice-model-lib.sh
. "$SCRIPT_DIR/voice-model-lib.sh"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,31p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
CMD="${1-}"; shift || true
DO_INSTALL=0
case "$CMD" in ensure|status|install) ;; *) printf 'error: unknown command %s\nhelp: bin/voice/voice-ensure.sh [status|ensure|install]\n' "$CMD" >&2; exit 2 ;; esac
while [ $# -gt 0 ]; do case "$1" in --install) DO_INSTALL=1; shift ;; *) shift ;; esac; done
[ "$CMD" = install ] && DO_INSTALL=1

have() { command -v "$1" >/dev/null 2>&1; }

# --- discover (adopt what stands) -------------------------------------------

find_piper() {
  if [ -n "${YMIR_PIPER_BIN:-}" ] && [ -x "$YMIR_PIPER_BIN" ]; then printf '%s' "$YMIR_PIPER_BIN"; return 0; fi
  local c
  if have piper; then command -v piper; return 0; fi
  local p
  for p in \
    "$YMIR_HOME/.venvs/piper/bin/piper" \
    "$HOME/.piper-venv/bin/piper" \
    "$HOME/.local/bin/piper" \
    "$HOME/.local/share/pipx/venvs/piper-tts/bin/piper"; do
    [ -x "$p" ] && { printf '%s' "$p"; return 0; }
  done
  return 1
}

find_voice() {
  if [ -n "${YMIR_PIPER_VOICE:-}" ] && [ -f "$YMIR_PIPER_VOICE" ]; then printf '%s' "$YMIR_PIPER_VOICE"; return 0; fi
  local p
  for p in "$VOICES_DIR/${PIPER_VOICE_NAME}.onnx" "$VOICES_DIR"/*.onnx \
           "$HOME/.local/share/piper-voices/${PIPER_VOICE_NAME}.onnx" "$HOME/.local/share/piper-voices"/*.onnx \
           "$HOME/.local/share/piper/voices/${PIPER_VOICE_NAME}.onnx" "$HOME/.local/share/piper/voices"/*.onnx \
           "/usr/share/piper-voices/${PIPER_VOICE_NAME}.onnx"; do
    [ -f "$p" ] && { printf '%s' "$p"; return 0; }
  done
  return 1
}

whisper_status() { [ -x "$SNOTRA_ENSURE" ] && "$SNOTRA_ENSURE" status 2>/dev/null; }

# --- Rödd's face (the voice's window) ----------------------------------------
# The face is FETCHED, never committed (RULES/39), so a fresh clone — and any clone whose
# pinned tag moved — carries no window. It is therefore part of the install and the
# repair surface, not something the operator has to remember: `voice-ensure install` and
# `eir fix` both build it, and `status` names it when it is missing or stale.
# The window is found wherever it is (the split, 2026-11-19): this tree while it is here, else its own home.
RODD_SETUP="$ROOT/apps/rodd/setup.sh"
if [ ! -x "$RODD_SETUP" ] && [ -r "$ROOT/bin/apps/app-path.sh" ]; then
  _win="$(bash "$ROOT/bin/apps/app-path.sh" rodd 2>/dev/null)" && [ -x "$_win/setup.sh" ] && RODD_SETUP="$_win/setup.sh"
  unset _win
fi
face_status() {
  if [ ! -x "$RODD_SETUP" ]; then printf 'absent'; return 0; fi
  # ONE word (plan 278): `setup.sh --check` already prints missing / stale:<why> / present, so a fallback
  # appended after it printed `missing` twice and split the status row over two lines.
  local o
  o="$("$RODD_SETUP" --check 2>/dev/null | head -1)"
  printf '%s' "${o:-missing}"
}

ensure_face() {
  local fst; fst="$(face_status)"
  [ "$fst" = present ] && return 0
  [ "$fst" = absent ] && { printf 'rodd: the window is not on this machine — bin/apps/apps.sh install rodd\n' >&2; return 1; }
  have npm || { printf 'rodd: npm is required to build the face (node is not on PATH)\n' >&2; return 1; }
  printf 'rodd: building the face (%s) …\n' "$fst" >&2
  "$RODD_SETUP" >&2 || { printf 'rodd: the face build failed — run apps/rodd/setup.sh by hand\n' >&2; return 1; }
}

status() {
  local p v ws="missing" ps="missing" fs vs vp
  whisper_status >/dev/null 2>&1 && ws="present"
  p="$(find_piper || true)"; v="$(find_voice || true)"
  [ -n "$p" ] && ps="present"
  fs="$(face_status)"
  vp="$(ymir_vad_model)"
  ymir_vad_verify "$vp" && vs="present" || vs="missing"
  printf 'voice[1]{stt,tts,piper,voice}:\n'
  printf '  "whisper.cpp (%s)","piper (%s)","%s","%s"\n' \
    "$ws" "$ps" "${p:-—}" "${v:-—}"
  printf 'vad[1]{state,file,means}:\n'
  printf '  "%s","%s","the turn boundary; fetched and checksummed, never committed"\n' "$vs" "$vp"
  # the speaker network (plan 450) is optional: without it the house still hears, it only cannot tell voices apart
  local sp ss="missing"; sp="$(ymir_speaker_model)"
  ymir_speaker_verify "$sp" && ss="present"
  printf 'speaker[1]{state,file,means}:\n'
  printf '  "%s","%s","the voice print (who is talking); fetched and checksummed, never committed"\n' "$ss" "$sp"
  printf 'rodd[1]{face,means}:\n'
  printf '  "%s","the voice window; built by apps/rodd/setup.sh, never committed"\n' "$fs"
  [ "$ws" = "present" ] && [ "$ps" = "present" ] && [ "$fs" = "present" ] && [ "$vs" = "present" ]
}

# --- install ----------------------------------------------------------------

install_piper() {
  local venv="$YMIR_HOME/.venvs/piper"
  if have pipx; then
    printf 'voice: installing piper-tts via pipx …\n' >&2
    pipx install piper-tts >/dev/null 2>&1 && have piper && { printf 'voice: piper installed (pipx)\n' >&2; return 0; }
  fi
  have python3 || { printf 'voice: python3 is required to install piper\n' >&2; return 1; }
  printf 'voice: creating a venv at %s and installing piper-tts …\n' "$venv" >&2
  python3 -m venv "$venv" >/dev/null 2>&1 || { printf 'voice: could not create %s (python3 venv?)\n' "$venv" >&2; return 1; }
  "$venv/bin/pip" install --quiet --upgrade pip >/dev/null 2>&1 || true
  if "$venv/bin/pip" install --quiet piper-tts >/dev/null 2>&1 && [ -x "$venv/bin/piper" ]; then
    printf 'voice: piper installed at %s/bin/piper\n' "$venv" >&2
    return 0
  fi
  printf 'voice: piper install failed — run: %s/bin/pip install piper-tts\n' "$venv" >&2
  return 1
}

install_voice() {
  mkdir -p "$VOICES_DIR"
  local name="$PIPER_VOICE_NAME"
  local lang="${name%%_*}" rest="${name#*_}" region speaker quality
  region="${rest%%-*}"; rest="${rest#*-}"; speaker="${rest%%-*}"; quality="${rest##*-}"
  local sub="$lang/${lang}_${region}/${speaker}/${quality}"
  local onnx="$PIPER_VOICE_BASE/$sub/${name}.onnx"
  local json="$PIPER_VOICE_BASE/$sub/${name}.onnx.json"
  have curl || { printf 'voice: curl is required to fetch a piper voice\n' >&2; return 1; }
  printf 'voice: fetching %s …\n' "$name" >&2
  if curl -fL --retry 3 -C - -o "$VOICES_DIR/${name}.onnx.part" "$onnx" >/dev/null 2>&1; then
    mv "$VOICES_DIR/${name}.onnx.part" "$VOICES_DIR/${name}.onnx"
  else
    rm -f "$VOICES_DIR/${name}.onnx.part"
    printf 'voice: voice fetch failed — check the name or the network\n' >&2
    return 1
  fi
  curl -fL --retry 3 -o "$VOICES_DIR/${name}.onnx.json" "$json" >/dev/null 2>&1 || true
  printf 'voice: voice seated at %s/%s.onnx\n' "$VOICES_DIR" "$name" >&2
  return 0
}

# The detector weights, from the pinned upstream into the data folder. A failure is LOUD: silence
# here would surface later as a dead turn boundary inside a working window.
install_vad() {
  if ! ymir_vad_fetch >/dev/null; then
    printf 'vad: could not seat the detector — the turn boundary will refuse until it is there\n' >&2
    return 1
  fi
  return 0
}

# The speaker network (voice prints). Optional: a failure is said, and the house simply cannot name voices.
install_speaker() {
  ymir_speaker_fetch >/dev/null || { printf 'speaker: could not seat the speaker network — voices stay anonymous\n' >&2; return 1; }
}

install_all() {
  # whisper (STT) — one road: systems/snotra/services/ear/snotra-ensure.sh owns it.
  if [ -x "$SNOTRA_ENSURE" ] && ! whisper_status >/dev/null 2>&1; then
    "$SNOTRA_ENSURE" install >/dev/null 2>&1 || true
  fi
  # piper (TTS) — adopt, else install, then its voice.
  if [ -z "$(find_piper || true)" ]; then install_piper || true; fi
  if [ -z "$(find_voice || true)" ]; then install_voice || true; fi
  install_vad || true
  install_speaker || true
  # the face (the window): fetched at the pinned tag, built here so a fresh install and an
  # update both end with a window that opens
  ensure_face || true
}

case "$CMD" in
  status) status; exit $? ;;
  install) install_all; status; exit $? ;;
  ensure)
    if status >/dev/null 2>&1; then status; exit 0; fi
    [ "$DO_INSTALL" = 1 ] || { printf 'voice[1]{state}:\n  "missing — re-run with --install"\n'; exit 1; }
    install_all; status; exit $?
    ;;
esac
