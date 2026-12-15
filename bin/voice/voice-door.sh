#!/usr/bin/env bash
# voice-door.sh — the real-time voice door: speak to Ymir on whatever seat you are at.
# card:
#   id: voice-door
#   does: raise, stop and inspect the real-time voice pipeline on this seat
#   when: start the voice; voice not answering; speech to speech; voice host status
#   run: bin/voice/voice-door.sh status
#   effect: read, write, gpu
# end card
#
# One door, two roles, decided by PROBE — never by a table:
#   host    this seat runs the streaming pipeline (VAD → ear → head → mouth) and
#           answers on a loopback Realtime socket
#   client  this seat's microphone and speakers are connected to a host, local or
#           on another machine, over an ssh tunnel (the host stays loopback-only)
#
# No machine name, address, key or path is written here: the host is read from
# the operator's own fleet registry ($YMIR_HOME) or given in the environment, and
# every setting has one documented default (RULES/07). Nothing private is stored
# in this repo (RULES/04).
#
# Usage:
#   voice-door.sh status            what this seat can do, and what answers now
#   voice-door.sh start             the one verb: raise the host if needed, open the tunnel,
#                                   and seat the voice in a herdr pane (or this terminal)
#   voice-door.sh stop [--host]     lower the client and tunnel; --host lowers the pipeline
#   voice-door.sh host [--stop] [--now]  raise/stop the pipeline here (--now: the operator says go, call or not)
#   voice-door.sh can-host          may the engine be raised here now? (ok <card|cpu>, or why not)
#   voice-door.sh gate [--install|--stop]  the door in front of the engine: wake on connect, fall back, lend the seat
#   voice-door.sh client            speak and listen here, against a host
#   voice-door.sh log [--lines N]   what the voice has DONE: turns, tool calls, well recalls
#   voice-door.sh plan              print exactly what would run, change nothing
#   voice-door.sh --install         install the engine into its own venv (asks first)
#
# Env (all optional, all defaulted):
#   YMIR_VOICE_PORT          host port                      (default 8890)
#   YMIR_VOICE_ENGINE_PORT   the engine's own port, when a gate holds YMIR_VOICE_PORT (default: the same port)
#   YMIR_VOICE_CARD_PORT     gate: a forwarded port to another seat's gate, tried before this engine
#   YMIR_VOICE_CARD_HOST     gate: that seat, as ssh knows it; the gate opens the forward itself
#   YMIR_VOICE_VRAM_MIB      card room one engine start needs  (default 1024 + 1024 per pipeline)
#   YMIR_VOICE_HOST          host machine, as ssh knows it  (default: probe fleet order)
#   YMIR_VOICE_STT           stt backend                     (default faster-whisper)
#   YMIR_VOICE_STT_MODEL     stt model                       (default small: multilingual)
#   YMIR_VOICE_STT_DEVICE    auto|cpu|cuda                   (default cpu)
#   YMIR_VOICE_STT_COMPUTE   compute type                    (default int8; float16 on a card)
#   YMIR_VOICE_STT_LANGUAGE  the language the ear hears      (default auto: detect each turn)
#   YMIR_VOICE_ANSWER_LANGUAGE  the tongue it answers in     (default auto: the one spoken to it)
#   YMIR_VOICE_TTS           tts backend                     (default kokoro; piper = the fast CPU mouth)
#   YMIR_VOICE_PIPER_MODEL   the Piper voice (.onnx)         (REQUIRED with TTS=piper)
#   YMIR_VOICE_PIPER_PORT    Piper's loopback port           (default 22491)
#   YMIR_VOICE_TTS_VOICE     kokoro voice                    (default af_nicole)
#   YMIR_VOICE_HEAD_URL      OpenAI-compatible chat endpoint  (default http://127.0.0.1:8080/v1)
#   YMIR_VOICE_HEAD_MODEL    the head model id               (REQUIRED to host)
#   YMIR_VOICE_HEAD_KEY_NAME vault key NAME for the head      (default: the seat's own
#                            rail key in ~/.pi/agent/auth.json)
#   YMIR_VOICE_HEAD_KEY_PROVIDER  the provider name in auth.json (default 'llama-swap';
#                            name the provider that fronts another seat's rail when the head is there)
#   YMIR_VOICE_MIN_SILENCE_MS  silence that ends a turn        (default 300)
#   YMIR_VOICE_REOPEN_MS     speculative reopen grace         (default 400)
#   YMIR_VOICE_SMART_TURN_WAIT_MS  endpointing ceiling         (default 500)
#   YMIR_VOICE_PANE          1 = seat the client in a herdr pane  (default 1; 0 = this terminal)
#   YMIR_VOICE_BARGE_IN      1 = let the microphone stay open while it speaks
#                            (default 0: the client blocks the mic during playback,
#                            because there is no echo cancellation — an open mic
#                            hears the assistant's own voice and answers it forever)
#   YMIR_VOICE_BIN           the speech-to-speech binary     (default: probed)
#   YMIR_VOICE_TORCH_THREADS PyTorch threads for the engine   (default: the engine's own)
#   YMIR_VOICE_UV            the uv that installs the engine  (default: uv on PATH)
#   YMIR_VOICE_VENV          the venv it lives in            (default $HOME/venvs/s2s)
#
#   YMIR_VOICE_TOOLS         0 = the client may not hand work over   (default 1: on)
#   YMIR_VOICE_NAME          the name it answers to             (default Vár)
#
# Exit: 0 ok · 1 not available (said why) · 2 usage.
set -u
VERSION="1.0.0"

ROOT="$(d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; s="$d"; while [ "$d" != / ] && { [ ! -d "$d/RULES" ] || [ ! -d "$d/.agents" ]; }; do d="$(dirname "$d")"; done; { [ -d "$d/RULES" ] && [ -d "$d/.agents" ]; } || d="$s"; printf '%s' "$d")"
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true; fi
YMIR_HOME="${YMIR_HOME:-}"; [ -n "$YMIR_HOME" ] || ymir_home_root YMIR_HOME 2>/dev/null || true

PORT="${YMIR_VOICE_PORT:-8890}"
HOST_MACHINE="${YMIR_VOICE_HOST:-}"
# this machine's own voice settings (plan 275): ~/.config/ymir/voice.env, per machine and never the shared home —
# one machine has a compute GPU and room for two conversations, another has neither. Only YMIR_VOICE_* keys are read.
if [ -r "${XDG_CONFIG_HOME:-$HOME/.config}/ymir/voice.env" ]; then
  while IFS='=' read -r _k _v; do
    case "$_k" in YMIR_VOICE_[A-Z_]*) [ -n "${!_k:-}" ] || export "$_k=$(printf '%s' "$_v" | tr -d "\"'")" ;; esac
  done < <(grep -E '^[[:space:]]*YMIR_VOICE_[A-Z_]+=' "${XDG_CONFIG_HOME:-$HOME/.config}/ymir/voice.env")
  # read before: the host was resolved above this block, so a machine that names ITSELF as the voice host was
  # still sent to the fleet's first ear (one machine to another)
  HOST_MACHINE="${YMIR_VOICE_HOST:-$HOST_MACHINE}"
fi
# read AFTER the machine's voice.env (2026-11-16: a Mac that named the multilingual `small` still got `small.en`)
STT="${YMIR_VOICE_STT:-faster-whisper}"
# A MULTILINGUAL EAR, AND A SMALL ONE (RULES/25): the default is the checkpoint every device can run. An `.en`
# checkpoint resolves every turn to English whatever tongue was spoken, which is why it is not the default; but
# `large-v3` needs several GB of weights and a card to keep up, so it is a machine's own choice in its voice.env
# or on YMIR_VOICE_STT_MODEL — never the default the whole fleet inherits.
STT_MODEL="${YMIR_VOICE_STT_MODEL:-small}"
STT_DEVICE="${YMIR_VOICE_STT_DEVICE:-cpu}"
# int8 is the compute type that needs no card (the CPU path); a machine that puts the ear on the card sets
# YMIR_VOICE_STT_COMPUTE=float16 (and YMIR_VOICE_GPU=on does both, below).
STT_COMPUTE="${YMIR_VOICE_STT_COMPUTE:-int8}"
# the language the ear transcribes in: 'auto' detects it each turn and forwards the code to the LLM and TTS,
# so each tongue is transcribed as itself (a multilingual checkpoint is required for this)
STT_LANGUAGE="${YMIR_VOICE_STT_LANGUAGE:-auto}"
# THE TONGUE IT ANSWERS IN (RULES/25). 'auto' — the neutral default — answers in the language it was spoken to.
# A code or a name ('sv', 'Swedish', 'en') pins one tongue whatever was spoken. No language of one operator's
# household is written into this door, which every fleet inherits.
ANSWER_LANGUAGE="${YMIR_VOICE_ANSWER_LANGUAGE:-auto}"
TTS="${YMIR_VOICE_TTS:-kokoro}"
TTS_VOICE="${YMIR_VOICE_TTS_VOICE:-af_nicole}"
HEAD_URL="${YMIR_VOICE_HEAD_URL:-http://127.0.0.1:8080/v1}"
HEAD_MODEL="${YMIR_VOICE_HEAD_MODEL:-}"
HEAD_KEY_NAME="${YMIR_VOICE_HEAD_KEY_NAME:-}"
MIN_SILENCE_MS="${YMIR_VOICE_MIN_SILENCE_MS:-700}"
VAD_THRESH="${YMIR_VOICE_VAD_THRESH:-0.45}"
MIN_SPEECH_MS="${YMIR_VOICE_MIN_SPEECH_MS:-200}"
REOPEN_MS="${YMIR_VOICE_REOPEN_MS:-600}"
SMART_TURN_WAIT_MS="${YMIR_VOICE_SMART_TURN_WAIT_MS:-1200}"
BARGE_IN="${YMIR_VOICE_BARGE_IN:-0}"
TOOLS_ON="${YMIR_VOICE_TOOLS:-1}"
PANE="${YMIR_VOICE_PANE:-1}"
# plan 423: with a gate, clients keep YMIR_VOICE_PORT and the engine sits behind it on its own port
ENGINE_PORT="${YMIR_VOICE_ENGINE_PORT:-$PORT}"
GATE_UNIT="ymir-voice-gate.service"
CHAT_SIZE="${YMIR_VOICE_CHAT_SIZE:-12}"
PIPELINES="${YMIR_VOICE_PIPELINES:-1}"
VOICE_NAME="${YMIR_VOICE_NAME:-Vár}"
OPERATOR_NAME="${YMIR_VOICE_OPERATOR:-Allfather}"
VENV="${YMIR_VOICE_VENV:-$HOME/venvs/s2s}"
STATE_DIR="${YMIR_HOME:-$HOME}/state/voice"
UNIT="ymir-voice-host.service"
# The engine lets the card go when nobody is on the line (plan 275 item 23): a watcher is
# raised beside it, and it stops the engine after a quiet window. See bin/voice/voice-idle.sh.
IDLE_UNIT="ymir-voice-idle.service"

# ── the head: ONE door, so a switch made in Rödd's settings and a start made in a
# shell cannot disagree. bin/voice/rodd-head.py resolves mode · base_url · model ·
# key (named in the vault, or typed into the panel and kept 0600 in the home). An
# environment value already set wins, which is how a one-off start stays possible.
RODD_RESOLVED_KEY=""
RODD_HEAD_MODE_RESOLVED="local"
RODD_HEAD_CLIENT="plain"
PROXY_PORT="${RODD_PROXY_PORT:-8893}"
if [ -z "$HEAD_MODEL" ] && [ -r "$ROOT/bin/voice/rodd-head.py" ]; then
  while IFS='=' read -r _k _v; do
    case "$_k" in
      RODD_HEAD_MODE)          RODD_HEAD_MODE_RESOLVED="$_v" ;;
      RODD_HEAD_ONLINE_CLIENT) RODD_HEAD_CLIENT="$_v" ;;
      RODD_VOICE_HEAD_URL)     [ -n "$HEAD_URL" ]   || HEAD_URL="$_v" ;;
      RODD_VOICE_HEAD_MODEL)   [ -n "$HEAD_MODEL" ] || HEAD_MODEL="$_v" ;;
      RODD_VOICE_HEAD_API_KEY) RODD_RESOLVED_KEY="$_v" ;;
    esac
  done < <(python3 "$ROOT/bin/voice/rodd-head.py" env --with-key 2>/dev/null || true)
  # an online head is reached through the loopback proxy, which is the only place the
  # headers a hosted gateway demands can be added (see bin/voice/head-proxy.py)
  if [ "$RODD_HEAD_MODE_RESOLVED" = "online" ]; then
    HEAD_URL="http://127.0.0.1:${PROXY_PORT}/v1"
  fi
fi

raise_head_proxy() {
  command -v systemd-run >/dev/null 2>&1 || return 0
  systemctl --user stop rodd-head-proxy.service 2>/dev/null || true
  mkdir -p "$STATE_DIR"
  # a one-off head named in the environment must reach the proxy too (it resolves the head itself, and without these
  # it exited "no online base url"). An ALLOW-LIST: a command line is readable by every user, so only addresses,
  # model ids and key NAMES go there, never a value of a *_KEY or *_TOKEN.
  local v; local -a penv=()
  for v in RODD_HEAD_MODE RODD_HEAD_UPSTREAM_TIMEOUT RODD_HEAD_FALLBACK_LOCAL RODD_HEAD_FALLBACK_MODELS \
           RODD_HEAD_{ONLINE,LOCAL}_{BASE_URL,MODEL,CLIENT,KEY_NAME}; do
    [ -n "${!v:-}" ] && penv+=(--setenv="$v=${!v}")
  done
  # plan 326.8: the proxy lives for the engine and no longer. PartOf binds a stop of the engine (its own idle stop, a
  # `host --stop`, Rödd's window closing) to the proxy, though the proxy is raised first — measured: it was still
  # running hours after the engine it served had been lowered.
  systemd-run --user --unit=rodd-head-proxy.service --collect \
    --property=PartOf="$UNIT" "${penv[@]}" \
    --property=StandardOutput=append:"$STATE_DIR/head-proxy.log" \
    --property=StandardError=append:"$STATE_DIR/head-proxy.log" \
    python3 "$ROOT/bin/voice/head-proxy.py" --port "$PROXY_PORT" >/dev/null 2>&1 || return 1
  for _ in $(seq 1 30); do
    curl -s -o /dev/null --max-time 1 "http://127.0.0.1:$PROXY_PORT/health" && return 0
    sleep 0.5
  done
  return 1
}

case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,55p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit 0 ;; esac
CMD="${1-}"; shift || true
DO_STOP=0; DO_INSTALL=0; DO_NOW="${YMIR_DESK_NOW:-0}"
case "$CMD" in status|which-host|host|can-host|gate|client|plan|--install|install|start|stop|log) ;; *) printf 'error: unknown command %s\nhelp: bin/voice/voice-door.sh [status|host|can-host|gate|client|plan|--install]\n' "$CMD" >&2; exit 2 ;; esac
[ "$CMD" = install ] && CMD=--install
while [ $# -gt 0 ]; do case "$1" in --stop) DO_STOP=1 ;; --install) DO_INSTALL=1 ;; --now) DO_NOW=1 ;; *) shift; continue ;; esac; shift; done

have() { command -v "$1" >/dev/null 2>&1; }
say() { printf '%s\n' "$*"; }
err() { printf '%s\n' "$*" >&2; }

# --- discovery (adopt what stands; never guess a binary) ---------------------

find_engine() {
  if [ -n "${YMIR_VOICE_BIN:-}" ] && [ -x "$YMIR_VOICE_BIN" ]; then printf '%s' "$YMIR_VOICE_BIN"; return 0; fi
  if [ -x "$VENV/bin/speech-to-speech" ]; then printf '%s' "$VENV/bin/speech-to-speech"; return 0; fi
  if have speech-to-speech; then command -v speech-to-speech; return 0; fi
  return 1
}

head_key() {
  if [ -n "$HEAD_KEY_NAME" ]; then
    local k
    . "$ROOT/bin/vault/hodd-lib.sh"
    hodd_read k "$HEAD_KEY_NAME" 2>/dev/null && printf '%s\n' "$k"
    return 0
  fi
  # the seat's own rail key: a standard pi path, never a served secret (RULES/07 default)
  python3 - "$HOME/.pi/agent/auth.json" "${YMIR_VOICE_HEAD_KEY_PROVIDER:-llama-swap}" <<'PY' 2>/dev/null
import json,sys
p=sys.argv[1]
import sys as _s
names = (_s.argv[2], "llama-swap", "llamacpp")
for name in dict.fromkeys(names):
    try: d=json.load(open(p))
    except Exception: raise SystemExit(0)
    v=d.get(name) if isinstance(d,dict) else None
    if isinstance(v,dict) and v.get("key"):
        print(v["key"]); raise SystemExit(0)
PY
}

# the operator's own registry: the ear order is the fleet's own opinion of who can host
fleet_order() {
  local f="${YMIR_HOME:-$HOME}/hodd/data/fleet.json"
  [ -r "$f" ] || return 0
  python3 - "$f" <<'PY' 2>/dev/null
import json,sys
try: d=json.load(open(sys.argv[1]))
except Exception: raise SystemExit(0)
for h in d.get("ear",[]): print(h)
PY
}

reachable() { timeout 6 ssh -o BatchMode=yes -o ConnectTimeout=5 "$1" true 2>/dev/null; }

resolve_host() {
  [ -n "$HOST_MACHINE" ] && { printf '%s' "$HOST_MACHINE"; return 0; }
  local h me first
  me="$(hostname -s)"
  # The fleet names its ear seats in preference order (fleet.json · ear[]), and the first of them is the seat
  # that hosts the engine. When that seat is THIS one the answer needs no network at all — and the ssh walk
  # below costs a 5 s timeout per seat that does not answer, which on this seat was 10.4 s on EVERY Rödd start
  # (measured 2026-11-14: the local seat fails ssh-to-self in 0.1 s, then two fleet seats each burn 5 s) for an
  # answer that was already under its own feet. A client seat is unchanged: the first seat is not it, so the
  # walk runs exactly as before.
  first="$(fleet_order | head -1)"
  [ -n "$first" ] && [ "$first" = "$me" ] && { printf '%s' "$me"; return 0; }
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    [ "$h" = "$me" ] && { printf '%s' "$me"; return 0; }   # never ssh to self: a dev seat has no key for its own login
    reachable "$h" && { printf '%s' "$h"; return 0; }
  done < <(fleet_order)
  return 1
}

# the ENGINE, never the gate in front of it: a gate answers while the engine sleeps
host_answers() { curl -s -o /dev/null --max-time 3 "http://127.0.0.1:$ENGINE_PORT/" || curl -s -o /dev/null --max-time 3 "http://127.0.0.1:$ENGINE_PORT/docs"; }

# the host's own loopback is the truth: ask it there, over ssh, not through a tunnel
host_answers_on() {
  local m="${1:-}"
  if [ -z "$m" ] || [ "$m" = "$(hostname -s)" ] || [ "$m" = localhost ]; then host_answers; return $?; fi
  timeout 8 ssh -o BatchMode=yes -o ConnectTimeout=5 "$m" \
    "curl -s -o /dev/null --max-time 3 http://127.0.0.1:$PORT/ || curl -s -o /dev/null --max-time 3 http://127.0.0.1:$PORT/docs" 2>/dev/null
}

# THE ANSWER-LANGUAGE CLAUSE, built from ANSWER_LANGUAGE (RULES/25). Neutral by default: the voice answers in
# the tongue it was spoken to, which is the one rule true in every home. A seat that wants one tongue pinned
# sets YMIR_VOICE_ANSWER_LANGUAGE there, and this prompt follows it — the door never carries a household's tongue.
answer_language_clause() {
  local want; want="$(printf '%s' "$ANSWER_LANGUAGE" | tr '[:upper:]' '[:lower:]' | tr -d "\"'")"
  case "$want" in
    ""|auto|neutral|same)
      printf '%s' "Answer in the language he spoke to you in; never switch tongue mid-answer." ;;
    *)
      printf '%s' "Always answer in $(printf '%s' "$ANSWER_LANGUAGE" | tr -d "\"'"), whatever language he addressed you in; never switch tongue mid-answer." ;;
  esac
}

PIPER_PORT="${YMIR_VOICE_PIPER_PORT:-22491}"

# the engine has no Piper backend of its own: Piper is served beside it, in the OpenAI shape it does speak
raise_piper() {
  command -v systemd-run >/dev/null 2>&1 || return 1
  systemctl --user stop rodd-piper.service 2>/dev/null || true
  mkdir -p "$STATE_DIR"
  systemd-run --user --unit=rodd-piper.service --collect \
    --property=PartOf="$UNIT" \
    --property=StandardOutput=append:"$STATE_DIR/piper.log" \
    --property=StandardError=append:"$STATE_DIR/piper.log" \
    --setenv=YMIR_VOICE_PIPER_PORT="$PIPER_PORT" \
    ${YMIR_VOICE_PIPER_MODEL:+--setenv=YMIR_VOICE_PIPER_MODEL="$YMIR_VOICE_PIPER_MODEL"} \
    "$VENV/bin/python" "$ROOT/bin/voice/piper-serve.py" >/dev/null 2>&1 || return 1
  for _ in $(seq 1 60); do
    curl -s -o /dev/null --max-time 1 "http://127.0.0.1:$PIPER_PORT/health" && return 0
    sleep 0.5
  done
  return 1
}

HOST_ARGV=()
build_host_argv() {
  local -a mouth=(--tts "$TTS" --kokoro_voice "$TTS_VOICE" --kokoro_lang_code a)
  [ "$TTS" != piper ] || mouth=(--tts openai --openai_tts_base_url "http://127.0.0.1:$PIPER_PORT/v1"
    --openai_tts_model piper --openai_tts_voice piper)
  HOST_ARGV=(
    --stt "$STT" --faster_whisper_stt_model_name "$STT_MODEL"
    --faster_whisper_stt_gen_language "$STT_LANGUAGE"
    --faster_whisper_stt_device "$STT_DEVICE" --faster_whisper_stt_compute_type "$STT_COMPUTE"
    "${mouth[@]}"
    --llm_backend chat-completions --responses_api_base_url "$HEAD_URL"
    --responses_api_stream true --model_name "$HEAD_MODEL"
    --init_chat_role system
    --init_chat_prompt "You are $VOICE_NAME, the voice of Rödd and $OPERATOR_NAME's voice. If he speaks while you are answering, his microphone may interrupt you — that is normal; stop and answer his new words at once. Speak in one or two short sentences. $(answer_language_clause) When he asks about his own notes, plans, lists or files, use search_home and read_home_file (never the vault — it is closed to you); when he asks you to record something, use add_todo; for any request with more than one step, FIRST call plan_write and read the numbered steps back to him, and only send after he approves the STEPS; check context_left on a long conversation so you summarise before the window fills; when he asks for work to be done, ask him out loud for permission first — call hand_over WITHOUT confirm, hear his yes, then call again with confirm=true; never send a worker on your own reading of his intent; after sending, tell him you will report when he asks, and when he asks whether a worker is done use errand_state and answer from it — never say a worker finished without checking; when a question is about past work or decisions, call recall first. Never claim a merge or a push: you dispatch, he decides. $(python3 "$ROOT/bin/voice/house_names.py" glossary)"
    --vad silero --thresh "$VAD_THRESH" --min_speech_ms "$MIN_SPEECH_MS" --min_silence_ms "$MIN_SILENCE_MS" --speculative_reopen_ms "$REOPEN_MS"
    --smart_turn_max_wait_ms "$SMART_TURN_WAIT_MS"
    --num_pipelines "$PIPELINES" --chat_size "${CHAT_SIZE:-12}"
    --log_transcripts --host 127.0.0.1 --port "$ENGINE_PORT" --log_level info
  )
  # plan 400 G2: a seat whose CPU PyTorch speaks from one core names its thread count (voice.env), no wrapper script
  case "${YMIR_VOICE_TORCH_THREADS:-}" in ''|*[!0-9]*) ;; *) HOST_ARGV+=(--torch_num_threads "$YMIR_VOICE_TORCH_THREADS") ;; esac
}

# the CUDA-12 wheels CTranslate2 needs when the ear runs on the card (RULES/07: probed, never assumed)
cuda_lib_path() {
  local sp="$VENV/lib/python3.12/site-packages/nvidia"
  [ -d "$sp/cublas/lib" ] || return 0
  printf '%s' "$sp/cublas/lib:$sp/cudnn/lib"
}

# does this machine put the ear and the voice on a compute card? (YMIR_VOICE_GPU=on, and a card that answers)
on_card() {
  local v="${YMIR_VOICE_GPU:-}"
  [ -n "$v" ] || v="$(sed -n 's/^[[:space:]]*YMIR_VOICE_GPU[[:space:]]*=[[:space:]]*//p' "${XDG_CONFIG_HOME:-$HOME/.config}/ymir/voice.env" 2>/dev/null | tail -1 | tr -d "\"'")"
  [ "$v" = on ] && command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1
}

# THE RAIL WINS (plan 423): the engine never takes room a rail model needs; one line says why when it stays down
card_fits() { YMIR_VOICE_PIPELINES="$PIPELINES" python3 "$ROOT/bin/voice/voice-card.py" fits; }

# The compute type the card can really do (plan 423 point 9): a card older than Volta has no float16 in CTranslate2,
# and the ear refused to load. Probed from the engine's own venv; float16 when the probe cannot be asked.
card_compute_type() {
  local out
  out="$("$VENV/bin/python" -c 'import ctranslate2 as c; t=c.get_supported_compute_types("cuda"); print("float16" if "float16" in t else "int8_float32")' 2>/dev/null)"
  printf '%s' "${out:-float16}"
}

# A card below compute capability 7.5 (Pascal and older) has no kernels in the default torch wheel, so the mouth
# died with "no kernel image is available". Such a card gets the CUDA 12.6 build into the engine's own venv.
fit_torch_to_card() {
  have nvidia-smi || return 0
  local cc
  cc="$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | head -1 | tr -d ' ')"
  case "$cc" in [0-9]*.[0-9]*) ;; *) return 0 ;; esac
  awk -v c="$cc" 'BEGIN { exit !(c + 0 < 7.5) }' || return 0
  local v="${YMIR_VOICE_OLD_CARD_TORCH:-2.11.0+cu126}"
  say "this card (compute capability $cc) needs torch $v"
  UV_HTTP_TIMEOUT="${UV_HTTP_TIMEOUT:-600}" uv pip install --python "$VENV/bin/python" "torch==$v" "torchaudio==$v" \
    --extra-index-url https://download.pytorch.org/whl/cu126 --index-strategy unsafe-best-match
}

# The engine starts with HF_HUB_OFFLINE=1, so the models are fetched at install time or it never starts. The G2P
# model is installed with uv too: the mouth's own download road calls pip, which a uv venv does not have.
fetch_voice_models() {
  uv pip install --python "$VENV/bin/python" \
    "en_core_web_sm @ https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl" || return 1
  "$VENV/bin/python" - "$STT_MODEL" "$TTS_VOICE" <<'PY'
import sys
from faster_whisper import download_model
from huggingface_hub import snapshot_download
download_model(sys.argv[1])
snapshot_download("hexgrad/Kokoro-82M", allow_patterns=["config.json", "*.pth", "voices/%s.pt" % sys.argv[2]])
snapshot_download("pipecat-ai/smart-turn-v3", allow_patterns=["*-cpu.onnx"])
import nltk, torch
nltk.download("punkt_tab"); nltk.download("averaged_perceptron_tagger_eng")
torch.hub.load("snakers4/silero-vad:master", "silero_vad", trust_repo=True, skip_validation=True)
PY
}

# The engine starts with HF_HUB_OFFLINE=1, so an ear checkpoint this machine never fetched kills it at start
# (2026-12-14: two seats installed with `small.en` met the default `small`). Look first; fetch it once if missing.
ensure_stt_model() {
  [ "$STT" = faster-whisper ] && [ -x "$VENV/bin/python" ] && [ ! -d "$STT_MODEL" ] || return 0
  "$VENV/bin/python" -c 'import sys; from faster_whisper import download_model; download_model(sys.argv[1], local_files_only=True)' \
    "$STT_MODEL" >/dev/null 2>&1 && return 0
  say "fetching the ear model $STT_MODEL (once)"
  "$VENV/bin/python" -c 'import sys; from faster_whisper import download_model; download_model(sys.argv[1])' "$STT_MODEL" >/dev/null 2>&1 \
    || { err "error: the ear model $STT_MODEL is not on this machine and did not download"; return 1; }
}

# --- commands ---------------------------------------------------------------

# may the engine be raised here, now? The gate asks before it wakes anything: "ok card", "ok cpu", or "no <why>"
cmd_can_host() {
  local why
  [ -n "$(find_engine || true)" ] || { say "no the engine is not installed here"; return 1; }
  why="$("$ROOT/bin/desk/in-call.sh" check --what "the voice engine" 2>&1)" || { say "no ${why##*$'\n'}"; return 1; }
  if on_card; then
    if ! systemctl --user is-active --quiet "$UNIT" 2>/dev/null; then
      why="$(card_fits)" || { say "no $why"; return 1; }
    fi
    say "ok card"; return 0
  fi
  say "ok cpu"
}

# the gate is a resident, so it runs from the pin, never from the tree this command happens to sit in
cmd_gate() {
  local units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" py="$VENV/bin/python" run_root
  if [ "$DO_STOP" = 1 ]; then
    systemctl --user disable --now "$GATE_UNIT" 2>/dev/null
    say "the gate is down"; return 0
  fi
  [ -x "$py" ] || { err "error: the engine's venv is absent; run: bin/voice/voice-door.sh --install"; return 1; }
  [ "$DO_INSTALL" = 1 ] || exec "$py" "$ROOT/bin/voice/voice-gate.py"
  run_root="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
  [ -r "$run_root/bin/voice/voice-gate.py" ] || { err "error: $run_root has no voice gate yet — flip the pin to a release that does"; return 1; }
  [ "$ENGINE_PORT" != "$PORT" ] || [ -n "${YMIR_VOICE_CARD_PORT:-}" ] || {
    err "error: nothing to stand in front of — set YMIR_VOICE_ENGINE_PORT (and/or YMIR_VOICE_CARD_PORT) in ~/.config/ymir/voice.env"; return 1; }
  mkdir -p "$units" "$STATE_DIR"
  cat > "$units/$GATE_UNIT" <<EOF
# rendered by voice-door.sh gate --install: wake on connect, CPU fallback, seat lending
[Unit]
Description=Ymir voice — the gate on :$PORT, in front of the engine
After=network-online.target
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
ExecStart=$py $run_root/bin/voice/voice-gate.py
Environment=YMIR_HOME=${YMIR_HOME:-}
Environment=PATH=$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now "$GATE_UNIT" || { err "error: the gate did not start — journalctl --user -u $GATE_UNIT"; return 1; }
  say "the gate is up on 127.0.0.1:$PORT"
}

cmd_status() {
  local eng host key road mouth=cpu gate=none
  if on_card; then STT_DEVICE=cuda; STT_COMPUTE=float16; mouth=cuda; fi
  if [ "$ENGINE_PORT" != "$PORT" ]; then
    if systemctl --user is-active --quiet "$GATE_UNIT" 2>/dev/null; then gate="up on $PORT, engine behind on $ENGINE_PORT"
    else gate="not running (engine on $ENGINE_PORT)"; fi
  fi
  eng="$(find_engine || true)"
  host="$(resolve_host || true)"
  key="$([ -n "$HEAD_KEY_NAME" ] && echo "ref:$HEAD_KEY_NAME" || echo "none")"
  road="local"
  [ -n "$host" ] && [ "$host" != "$(hostname -s)" ] && road="tunnel"
  printf 'voice[11]{key,value}:\n'
  printf '  "engine","%s"\n' "${eng:-ABSENT — run: voice-door.sh --install}"
  printf '  "port","%s"\n' "$PORT"
  printf '  "host seat","%s"\n' "${host:-none reachable}"
  printf '  "road","%s"\n' "$road"
  printf '  "head","%s %s"\n' "$HEAD_URL" "${HEAD_MODEL:-MODEL-UNSET}"
  printf '  "head key","%s"\n' "$key"
  printf '  "ear","%s · %s · %s · tongue %s"\n' "$STT_MODEL" "$STT_DEVICE" "$STT_COMPUTE" "$STT_LANGUAGE"
  if [ "$TTS" = piper ]; then printf '  "mouth","piper · %s · cpu"\n' "$([ -n "${YMIR_VOICE_PIPER_MODEL:-}" ] && basename "$YMIR_VOICE_PIPER_MODEL" .onnx || echo VOICE-UNSET)"
  else printf '  "mouth","%s · %s · %s"\n' "$TTS" "$TTS_VOICE" "$mouth"; fi
  printf '  "gate","%s"\n' "$gate"
  printf '  "answers in","%s"\n' "$ANSWER_LANGUAGE"
  local now=no
  if [ -n "$host" ] && host_answers_on "$host"; then now='yes (on the host seat)'
  elif [ "${gate%% *}" = up ]; then now='asleep — the gate wakes it on connect'; fi
  printf '  "answers now","%s"\n' "$now"
  [ -n "${eng:-}" ] || return 1
  return 0
}

cmd_plan() {
  local eng
  eng="$(find_engine || echo "$VENV/bin/speech-to-speech")"
  say "# host on this seat:"
  say "systemd-run --user --unit=$UNIT --collect \\"
  say "  --setenv=VIRTUAL_ENV=$VENV --setenv=PATH=$VENV/bin:/usr/local/bin:/usr/bin:/bin \\"
  build_host_argv; printf '  %s serve' "$eng"; printf ' %q' "${HOST_ARGV[@]}"; printf '\n' 
  say "# client on this seat (tunnel keeps the host loopback-only):"
  say "ssh -N -L $PORT:127.0.0.1:$PORT <host seat> &"
  say "$eng talk --url ws://127.0.0.1:$PORT/v1/realtime --log-transcripts"
  return 0
}

cmd_host() {
  local eng hk
  if [ "$DO_STOP" = 1 ]; then
    systemctl --user stop "$IDLE_UNIT" 2>/dev/null || true
    systemctl --user stop "$UNIT" 2>/dev/null && say "stopped $UNIT" || say "was not running"
    systemctl --user stop rodd-head-proxy.service 2>/dev/null || true   # one raised before PartOf existed
    systemctl --user stop rodd-piper.service 2>/dev/null || true
    return 0
  fi
  eng="$(find_engine || true)"
  [ -n "$eng" ] || { err "error: the engine is absent; run: bin/voice/voice-door.sh --install"; return 1; }
  if [ -z "$HEAD_MODEL" ]; then
    err "error: YMIR_VOICE_HEAD_MODEL is unset — this door refuses to guess a brain (RULES/07)."
    err "hint: any model the seat's own catalog lists, e.g. 'bin/model/catalog.sh' then set it."
    return 1
  fi
  if [ "$TTS" = piper ] && [ -z "${YMIR_VOICE_PIPER_MODEL:-}" ]; then
    err "error: YMIR_VOICE_PIPER_MODEL is unset — name a Piper voice (.onnx) in ~/.config/ymir/voice.env"
    return 1
  fi
  # the resolver's key wins: it knows WHICH key the chosen head needs (the rail's own
  # key for local, the named or typed one for an online endpoint). Falling back to
  # the rail key for an online head sent the wrong bearer and the engine answered 400.
  if [ -n "$RODD_RESOLVED_KEY" ]; then hk="$RODD_RESOLVED_KEY"; else hk="$(head_key || true)"; fi
  # NO KEY ON A COMMAND LINE (found 2026-11-20 while proving plan 326.8): the key rode the engine's argv, which
  # any local user reads in `ps` and /proc/<pid>/cmdline. An online head is reached through the loopback proxy,
  # which adds its own bearer and never forwards the engine's — so the engine needs no key there at all. A local
  # head still needs one, and it goes by environment (OPENAI_API_KEY, which the engine's client reads), readable
  # only by its owner.
  [ "${RODD_HEAD_MODE_RESOLVED:-local}" = "online" ] && hk=""
  # THE DESK STAYS WHOLE (plan 271, the Allfather 2026-11-12: "it needs to work if I'm in Discord also").
  # Two separate facts, kept apart:
  #  1. The `serve` road opens NO microphone — Rödd's window captures through the browser and the sound
  #     server shares the device — so a held mic is no reason to refuse the engine itself (the 2026-11-09
  #     refusal belongs to the `talk` road, which does open the device; see cmd_client).
  #  2. A dev seat's display GPU is not the engine's: on a dev seat Kokoro and the ear run on the CPU,
  #     whatever was asked (the same pin as kokoro-serve), so the engine cannot disturb a call's browser.
  # What the helm may not do is START things at the operator's desk during a call: the guard is asked,
  # and only the operator's explicit --now (Rödd's own start and restart pass it) goes through.
  "$ROOT/bin/desk/in-call.sh" check $([ "$DO_NOW" = 1 ] && echo --now) --what "the voice engine" || return 3
  local desk_role; desk_role="$("$ROOT/bin/desk/in-call.sh" role 2>/dev/null | head -1)"
  local -a engine_pin=()
  # The machine's own choice comes first (plan 275, 2026-11-12): ~/.config/ymir/voice.env is per machine, never the
  # shared home, because one machine has a free compute GPU and another has none. YMIR_VOICE_GPU=on puts the ear and
  # the voice on the GPU: on the dev machine the card sat at 0 % while Kokoro on the CPU took 28 s to its first word.
  # The Allfather: "It was much faster with the voice back before."
  local _vgpu="${YMIR_VOICE_GPU:-}"
  [ -n "$_vgpu" ] || _vgpu="$(sed -n 's/^[[:space:]]*YMIR_VOICE_GPU[[:space:]]*=[[:space:]]*//p' "${XDG_CONFIG_HOME:-$HOME/.config}/ymir/voice.env" 2>/dev/null | tail -1 | tr -d "\"'")"
  if [ "$_vgpu" = on ] && command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
    # A call on a dev seat keeps the engine on the CPU even through --now: the dev card drives the
    # display and the call's browser shares its driver state (test_voice_beside_call.sh, plan 271).
    if [ "$desk_role" = dev ] && ! "$ROOT/bin/desk/in-call.sh" check --what "the voice engine" >/dev/null 2>&1; then
      STT_DEVICE=cpu; STT_COMPUTE=int8
      engine_pin=(--device cpu)
      CUDA_VISIBLE_DEVICES=""
      say "voice on the CPU beside a call (a dev seat's card belongs to the call)"
    else
      STT_DEVICE=cuda; STT_COMPUTE="${YMIR_VOICE_STT_COMPUTE:-$(card_compute_type)}"
      engine_pin=(--device cuda)
      unset CUDA_VISIBLE_DEVICES
      say "voice on the GPU (YMIR_VOICE_GPU=on for this machine)"
    fi
  elif [ "$_vgpu" = off ] || [ "$desk_role" = dev ]; then
    STT_DEVICE=cpu; STT_COMPUTE=int8
    engine_pin=(--device cpu)
    CUDA_VISIBLE_DEVICES=""
  fi
  # THE HOUSE'S NAMES: the engine in the venv is started through house-engine.py, which teaches its ear and mouth
  # (bin/voice/house-names.tsv). Another engine binary (YMIR_VOICE_BIN) is started as it is.
  local -a serve=("$eng")
  [ "$eng" != "$VENV/bin/speech-to-speech" ] || [ ! -x "$VENV/bin/python" ] || serve=("$VENV/bin/python" "$ROOT/bin/voice/house-engine.py")
  local cu; cu="$(cuda_lib_path || true)"
  # YMIR_VOICE_DRY=1 prints what would be raised, IN THE ORDER IT WOULD RUN, and changes nothing (the tests, and
  # a look before a leap). The ORDER is the point, so the dry run states it as numbered steps: the head proxy is
  # PartOf the engine, so the engine is stopped FIRST — a proxy raised before that stop was killed by it, and the
  # engine's warm-up then met a closed door (APIConnectionError at start-up).
  if [ "${YMIR_VOICE_DRY:-0}" = 1 ]; then
    build_host_argv
    if [ "${RODD_HEAD_MODE_RESOLVED:-local}" = "online" ]; then
      say "dry: 1/3 stop $UNIT (the head proxy is PartOf it, so it goes with the stop)"
      say "dry: 2/3 raise the head proxy on the loopback port"
    else
      say "dry: 1/3 stop $UNIT (no head proxy: the head is local)"
      say "dry: 2/3 no head proxy to raise — the head is local"
    fi
    say "dry: 3/3 raise $UNIT: ${serve[*]} serve ${engine_pin[*]:-} stt_device=$STT_DEVICE CUDA_VISIBLE_DEVICES=${CUDA_VISIBLE_DEVICES-<unset>}"
    return 0
  fi
  mkdir -p "$STATE_DIR"
  ensure_stt_model || return 1
  # STOP BEFORE RAISING (2026-12-05). The proxy is PartOf the engine, so stopping the engine stops the proxy. The
  # proxy used to be raised FIRST and then the old unit stopped — which killed the proxy that had just been raised,
  # and the engine's warm-up then met a closed door ("APIConnectionError: Connection error" at start-up).
  systemctl --user stop "$UNIT" 2>/dev/null || true
  local room
  if [ "$_vgpu" = on ] && ! room="$(card_fits)"; then err "refused: $room"; return 4; fi
  if [ "${RODD_HEAD_MODE_RESOLVED:-local}" = "online" ]; then
    raise_head_proxy || err "warning: the head proxy did not answer on $PROXY_PORT — the head may refuse"
  fi
  if [ "$TTS" = piper ] && ! raise_piper; then err "error: the Piper mouth did not come up — read $STATE_DIR/piper.log"; return 1; fi
  build_host_argv
  # CUDA_MODULE_LOADING=LAZY (2026-11-14, plan 275 item 10): the engine's import initialises every CUDA module
  # for every kernel it might ever use, before it can answer. Measured on this machine, same command, same card:
  # 52.7 s eager against 33.9 s lazy on a cold cache, and 31.6 s against 28.3 s warm — the first kernels pay a
  # little more later, which for a voice engine is nothing beside a window that will not open. LAZY is the
  # default here and YMIR_VOICE_CUDA_MODULE_LOADING=eager restores the old path, named, when a driver dislikes it.
  systemd-run --user --unit="$UNIT" --collect \
    --setenv=VIRTUAL_ENV="$VENV" \
    --setenv=PATH="$VENV/bin:/usr/local/bin:/usr/bin:/bin" \
    --setenv=HF_HUB_DISABLE_XET=1 \
    --setenv=HF_HUB_OFFLINE=1 \
    --setenv=CUDA_MODULE_LOADING="${YMIR_VOICE_CUDA_MODULE_LOADING:-LAZY}" \
    ${CUDA_VISIBLE_DEVICES+--setenv=CUDA_VISIBLE_DEVICES="$CUDA_VISIBLE_DEVICES"} \
    ${cu:+--setenv=LD_LIBRARY_PATH="$cu"} \
    ${hk:+--setenv=OPENAI_API_KEY="$hk"} \
    --property=StandardOutput=append:"$STATE_DIR/host.log" \
    --property=StandardError=append:"$STATE_DIR/host.log" \
    "${serve[@]}" serve "${HOST_ARGV[@]}" "${engine_pin[@]}" >/dev/null || {
      err "error: could not raise $UNIT"; return 1; }
  printf '%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z) unit=$UNIT port=$ENGINE_PORT head=$HEAD_URL/$HEAD_MODEL" >> "$STATE_DIR/host.seat"
  # THE CARD IS BORROWED, NOT KEPT (plan 275 item 23). Raise the idle watcher beside the
  # engine: after YMIR_VOICE_IDLE_SECONDS with no session in use it stops the engine and the
  # card is free for the rail. It is best-effort by design — an engine that runs and never
  # lets go is worse, but a missing watcher must not stop the voice from working.
  if [ "${YMIR_VOICE_IDLE_SECONDS:-300}" != 0 ] && command -v systemd-run >/dev/null 2>&1; then
    systemctl --user stop "$IDLE_UNIT" 2>/dev/null || true
    # BindsTo + After (plan 326.8): the watcher ends whenever the engine does, by any road — a crash included
    systemd-run --user --unit="$IDLE_UNIT" --collect \
      --property=BindsTo="$UNIT" --property=After="$UNIT" \
      --property=StandardOutput=append:"$STATE_DIR/idle.log" \
      --property=StandardError=append:"$STATE_DIR/idle.log" \
      --setenv=YMIR_VOICE_PORT="$ENGINE_PORT" \
      --setenv=YMIR_VOICE_ON_CARD="$([ "$_vgpu" = on ] && echo 1 || echo 0)" \
      --setenv=YMIR_VOICE_PIPELINES="$PIPELINES" \
      ${YMIR_VOICE_HEAD_KEY_PROVIDER:+--setenv=YMIR_VOICE_HEAD_KEY_PROVIDER="$YMIR_VOICE_HEAD_KEY_PROVIDER"} \
      --setenv=YMIR_VOICE_IDLE_SECONDS="${YMIR_VOICE_IDLE_SECONDS:-300}" \
      "$ROOT/bin/voice/voice-idle.sh" watch >/dev/null 2>&1 \
      || err "warning: the idle watcher did not start — the engine will hold the card until it is stopped"
  fi
  for _ in $(seq 1 90); do host_answers && { say "host up on 127.0.0.1:$ENGINE_PORT (log: $STATE_DIR/host.log)"; return 0; }; sleep 1; done
  err "error: $UNIT started but nothing answers on $ENGINE_PORT yet — read $STATE_DIR/host.log"
  return 1
}

cmd_client() {
  local eng host
  eng="$(find_engine || true)"
  [ -n "$eng" ] || { err "error: the engine is absent; run: bin/voice/voice-door.sh --install"; return 1; }
  # The `talk` road DOES open a capture device, so it keeps the refusal a call earns — and it never flips a
  # Bluetooth headset's profile behind the operator's back: opening a capture stream on a headset in A2DP
  # drops the call's audio (plan 271). Asked of the one door; the operator's --now is the only way past.
  if [ "$DO_NOW" != 1 ]; then
    "$ROOT/bin/desk/in-call.sh" check --what "the voice client (it opens the microphone)" || return 3
    if "$ROOT/bin/desk/in-call.sh" bluetooth 2>/dev/null; then
      err "refused: the active microphone is a Bluetooth headset — opening it here would flip its profile and drop the headset's audio"
      err "hint: use the machine's own microphone (set YMIR_VOICE_INPUT_DEVICE), or pass --now"
      return 3
    fi
  fi
  host="$(resolve_host || true)"
  [ -n "$host" ] || { err "error: no host seat reachable — set YMIR_VOICE_HOST, or run 'host' here"; return 1; }
  if [ "$host" != "$(hostname -s)" ]; then
    if ! host_answers; then
      ssh -f -N -o ExitOnForwardFailure=yes -L "$PORT:127.0.0.1:$PORT" "$host" || {
        err "error: could not open the tunnel to the host seat"; return 1; }
      say "tunnel open: local $PORT → the host's own loopback"
    fi
  fi
  local -a argv=("$eng" talk --url "ws://127.0.0.1:$PORT/v1/realtime" --log-transcripts)
  local -a extra=()
  # half-duplex by default (see the header): the speakers and the microphone share one room
  [ "$BARGE_IN" = 1 ] || extra+=(--block-mic-during-playback)
  # capture from the source the operator names, never a surprise default
  [ -n "${YMIR_VOICE_INPUT_DEVICE:-}" ] && extra+=(--input-device "$YMIR_VOICE_INPUT_DEVICE")
  # the hands: a tool module, importable from the repo's voice shelf
  if [ "$TOOLS_ON" = 1 ] && [ -r "$ROOT/bin/voice/voice_tools.py" ]; then
    # carried ON the command, not in this shell's env: a herdr pane does not inherit it
    argv=(env "PYTHONPATH=$ROOT/bin/voice${PYTHONPATH:+:$PYTHONPATH}" "${argv[@]}")
    extra+=(--tool-module voice_tools)
  fi
  # a herdr pane is preferred: the voice sits beside the work, not in a stray window
  export YMIR_VOICE_HOST_SEAT="$host" YMIR_VOICE_CHAT_SIZE="$CHAT_SIZE"
  if [ "$PANE" = 1 ] && [ -x "$ROOT/bin/seat/herdr-run.sh" ] \
     && "$ROOT/bin/seat/herdr-run.sh" available >/dev/null 2>&1; then
    say "seating the voice in a herdr pane"
    exec "$ROOT/bin/seat/herdr-run.sh" run voice -- "${argv[@]}" "${extra[@]}" "$@"
  fi
  exec "${argv[@]}" "${extra[@]}" "$@"
}

cmd_install() {
  [ "$DO_INSTALL" = 1 ] || { err "this installs software; re-run with --install to confirm"; return 2; }
  # plan 400 G2: the seat names its own uv; the first one on PATH may belong to another tool's install
  local uv="${YMIR_VOICE_UV:-uv}"
  have "$uv" || { err "error: uv is required (the engine lives in its own venv, never a system python); name one with YMIR_VOICE_UV"; return 1; }
  { [ -x "$VENV/bin/python" ] || "$uv" venv --python 3.12 "$VENV"; } && "$uv" pip install --python "$VENV/bin/python" "speech-to-speech[faster-whisper,kokoro]" || return 1
  fit_torch_to_card || { err "error: the torch build for this card did not install"; return 1; }
  fetch_voice_models || { err "error: the voice models did not download"; return 1; }
  say "installed into $VENV — nothing was installed into a system python, a pi tool env, or kokoro-cli's env"
}

# --- the two verbs the operator actually uses ---------------------------------

close_stale_voice_tabs() {
  command -v herdr >/dev/null 2>&1 || return 0
  [ "${HERDR_ENV:-}" = 1 ] || return 0
  herdr tab list 2>/dev/null | python3 -c '
import json,sys
try: data=json.load(sys.stdin)["result"]["tabs"]
except Exception: raise SystemExit(0)
for t in data:
    label=(t.get("label") or "")
    if label.startswith("Rödd") or label.endswith(":voice"):
        print(t["tab_id"])
' 2>/dev/null | while read -r tab; do [ -n "$tab" ] && herdr tab close "$tab" >/dev/null 2>&1; done
}

cmd_start() {
  local eng host
  eng="$(find_engine || true)"
  [ -n "$eng" ] || { err "error: the engine is absent; run: bin/voice/voice-door.sh --install"; return 1; }
  close_stale_voice_tabs
  host="$(resolve_host || true)"
  [ -n "$host" ] || { err "error: no seat can host yet — set YMIR_VOICE_HOST, then run 'host' there"; return 1; }
  if [ "$host" = "$(hostname -s)" ] || [ "$host" = localhost ]; then
    cmd_host || return 1
  elif ! host_answers_on "$host"; then
    say "raising the pipeline on the host seat…"
    ssh -o BatchMode=yes "$host" \
      "cd ~/ymir && YMIR_VOICE_HEAD_MODEL='${HEAD_MODEL}' YMIR_VOICE_STT_DEVICE='${STT_DEVICE}' YMIR_VOICE_STT_COMPUTE='${STT_COMPUTE}' ./bin/voice/voice-door.sh host" 2>&1 | tail -2
  fi
  cmd_client "$@"
}

cmd_stop() {
  local host
  for p in $(pgrep -f 'speech-to-speech[ ]talk' 2>/dev/null); do kill "$p" 2>/dev/null; done
  for t in $(pgrep -f "ssh [^ ]*-L $PORT:127.0.0.1:$PORT" 2>/dev/null); do kill "$t" 2>/dev/null; done
  say "client and tunnel lowered here"
  if [ "$DO_STOP" = 1 ]; then
    host="$(resolve_host || true)"
    if [ -n "$host" ] && [ "$host" != "$(hostname -s)" ]; then
      ssh -o BatchMode=yes "$host" "cd ~/ymir && ./bin/voice/voice-door.sh host --stop" 2>&1 | tail -1
    else
      systemctl --user stop "$IDLE_UNIT" 2>/dev/null || true
      systemctl --user stop "$UNIT" 2>/dev/null && say "pipeline lowered here" || say "no pipeline was running here"
    fi
  else
    say "the pipeline stays up on the host seat (lower it with: voice-door.sh stop --host)"
  fi
}

cmd_log() {
  local lines="${1:-40}" host dir
  host="$(resolve_host || true)"
  dir="${YMIR_HOME:?the home is resolved at the top of this door}/state/voice"
  printf 'voice_activity[%s]{when,event,detail}:\n' "$(date +%Y-%m-%dT%H:%M:%S%z)"
  if ls "$dir"/activity-*.jsonl >/dev/null 2>&1; then
    python3 - "$dir" "$lines" <<'PY'
import glob, json, sys
dir_, n = sys.argv[1], int(sys.argv[2])
rows = []
for f in sorted(glob.glob(dir_ + "/activity-*.jsonl"))[-2:]:
    for line in open(f, encoding="utf-8", errors="ignore"):
        try: rows.append(json.loads(line))
        except Exception: pass
for r in rows[-n:]:
    detail = r.get("output") or r.get("error") or json.dumps(r.get("args", {}), ensure_ascii=False)
    print(f'  "{r.get("ts","")}","{r.get("event","")}","{r.get("tool","")} {str(detail)[:120]}"')
PY
  else
    printf '  "%s","none","no tool has been used yet"\n' "$(date +%Y-%m-%dT%H:%M:%S%z)"
  fi
  if [ -n "$host" ]; then
    printf '# turns, from the host seat log:\n'
    timeout 12 ssh -o BatchMode=yes -o ConnectTimeout=5 "$host" \
      'h=$(bash -lc '. ~/ymir/bin/vault/hoard-lib.sh >/dev/null 2>&1; ymir_home_root YMIR_HOME >/dev/null 2>&1; printf %s "$YMIR_HOME"' 2>/dev/null); d="$h/state/voice/host.log"; tail -n 800 "$d" 2>/dev/null | grep -E "USER:|ASSISTANT:|latency:" | tail -n '"$lines" 2>/dev/null | cut -c1-160
  fi
}

case "$CMD" in
  status)  cmd_status ;;
  which-host) resolve_host ;;   # the ONE answer to "where does the engine live" (Rödd asks this, plan 275)
  plan)    cmd_plan ;;
  host)    cmd_host ;;
  can-host) cmd_can_host ;;
  gate)    cmd_gate ;;
  client)  cmd_client "$@" ;;
  start)   cmd_start "$@" ;;
  stop)    cmd_stop ;;
  log)     cmd_log "${1:-40}" ;;
  --install) cmd_install ;;
esac
