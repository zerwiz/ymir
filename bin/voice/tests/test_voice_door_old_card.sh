#!/usr/bin/env bash
# test_voice_door_old_card.sh — the voice door on a card older than Volta, and a one-off head (plan 423 point 9).
#
#   1. The ear's compute type is what the card can do: no float16 means int8_float32.
#   2. A card below compute capability 7.5 gets the torch build that has its kernels; a newer card is left alone.
#   3. YMIR_VOICE_GPU=off pins the whole engine to the CPU, on any seat.
#   4. A head named in the environment reaches the head proxy; no key or token ever goes on its command line.
#   5. --install reuses its venv, fails aloud when torch or the models fail, and fetches the seat's own models.
#   6. The gate runs this test.
#
# Usage: test_voice_door_old_card.sh
# Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
DOOR="$ROOT/bin/voice/voice-door.sh"

pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/venv/bin" "$TMP/home" "$TMP/config"
fn() { awk "/^$1\\(\\) \\{/,/^\\}/" "$DOOR"; }
have() { command -v "$1" >/dev/null 2>&1; }
say() { printf '%s\n' "$*"; }
eval "$(fn card_compute_type)"; eval "$(fn fit_torch_to_card)"; eval "$(fn raise_head_proxy)"
VENV="$TMP/venv"; PATH="$TMP/bin:$PATH"

printf '#!/usr/bin/env bash\necho int8_float32\n' > "$VENV/bin/python"; chmod +x "$VENV/bin/python"
[ "$(card_compute_type)" = int8_float32 ] && ok "a card without float16 gets int8_float32" || bad "compute type"
printf '#!/usr/bin/env bash\nexit 1\n' > "$VENV/bin/python"
[ "$(card_compute_type)" = float16 ] && ok "an unanswered probe keeps float16" || bad "probe fallback"

printf '#!/usr/bin/env bash\necho "uv $*"\n' > "$TMP/bin/uv"
printf '#!/usr/bin/env bash\necho "$FAKE_CC"\n' > "$TMP/bin/nvidia-smi"
chmod +x "$TMP/bin/uv" "$TMP/bin/nvidia-smi"
case "$(FAKE_CC=6.1 fit_torch_to_card)" in *cu126*) ok "compute capability 6.1 gets the CUDA 12.6 torch" ;; *) bad "old card torch" ;; esac
[ -z "$(FAKE_CC=8.6 fit_torch_to_card)" ] && ok "a newer card is left alone" || bad "new card was changed"

printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "%s/argv"\n' "$TMP" > "$TMP/bin/systemd-run"
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/systemctl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/bin/curl"
chmod +x "$TMP/bin/systemd-run" "$TMP/bin/systemctl" "$TMP/bin/curl"
STATE_DIR="$TMP/state"; UNIT=u.service; PROXY_PORT=1
(
  export RODD_HEAD_ONLINE_MODEL=m1 RODD_HEAD_ONLINE_KEY_NAME=pi:some-provider
  export RODD_HEAD_API_KEY=s3cret-a RODD_HEAD_FALLBACK_LOCAL_KEY=s3cret-b RODD_HEAD_NEW_TOKEN=s3cret-c
  raise_head_proxy
)
grep -qx -- '--setenv=RODD_HEAD_ONLINE_MODEL=m1' "$TMP/argv" && ok "a one-off head reaches the proxy" || bad "proxy env"
grep -qx -- '--setenv=RODD_HEAD_ONLINE_KEY_NAME=pi:some-provider' "$TMP/argv" && ok "a key NAME reaches the proxy" || bad "proxy key name"
grep -q s3cret "$TMP/argv" && bad "a key is on a command line" "$(grep -o 'RODD_HEAD_[A-Z_]*=s3cret' "$TMP/argv" | cut -d= -f1 | tr '\n' ' ')" || ok "no key or token on the command line"

# ── the install road, with a fake uv and a fake venv python ──
eval "$(fn cmd_install)"; eval "$(fn fetch_voice_models)"
err() { printf '%s\n' "$*"; }
printf '#!/usr/bin/env bash\necho "$*" >> "%s/uv.log"\n' "$TMP" > "$TMP/bin/uv"
VENV="$TMP/fresh"; DO_INSTALL=1; STT_MODEL=stt-x; TTS_VOICE=voice-y
install_with() { ( T=$1 M=$2; fit_torch_to_card() { return "$T"; }; fetch_voice_models() { return "$M"; }; : > "$TMP/uv.log"; cmd_install ) 2>&1; }
install_with 0 0 >/dev/null
grep -q '^venv ' "$TMP/uv.log" && ok "a first install makes the venv" || bad "first install made no venv"
mkdir -p "$VENV/bin"; printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "%s/py.argv"\n' "$TMP" > "$VENV/bin/python"; chmod +x "$VENV/bin/python"
install_with 0 0 >/dev/null; rc=$?
{ [ $rc = 0 ] && ! grep -q '^venv ' "$TMP/uv.log"; } && ok "a second install reuses the venv" || bad "second install" "rc=$rc"
out=$(install_with 1 0); rc=$?
case "$rc:$out" in "1:"*"the torch build for this card did not install"*) ok "a torch failure stops the install" ;; *) bad "torch failure" "rc=$rc $out" ;; esac
out=$(install_with 0 1); rc=$?
case "$rc:$out" in "1:"*"the voice models did not download"*) ok "a model failure stops the install" ;; *) bad "model failure" "rc=$rc $out" ;; esac
: > "$TMP/uv.log"; fetch_voice_models
[ "$(tr '\n' ' ' < "$TMP/py.argv")" = "- stt-x voice-y " ] && ok "the seat's ear and voice are the ones fetched" || bad "model args" "$(tr '\n' ' ' < "$TMP/py.argv")"

# ── plan 400 G2: the threads and the installer are settings, not a wrapper script and whatever uv is first ──
eval "$(fn build_host_argv)"; eval "$(fn answer_language_clause)"
argv_with() { ( set +u; YMIR_VOICE_TORCH_THREADS="$1"; TTS=kokoro; ANSWER_LANGUAGE=auto; build_host_argv; printf '%s ' "${HOST_ARGV[@]}" ); }
case "$(argv_with 4)" in *"--torch_num_threads 4 "*) ok "YMIR_VOICE_TORCH_THREADS reaches the engine" ;; *) bad "torch threads" ;; esac
case "$(argv_with '')" in *torch_num_threads*) bad "unset threads must not be passed" ;; *) ok "unset, the engine keeps its own threads" ;; esac
case "$(argv_with 'x;rm')" in *torch_num_threads*) bad "a thread count that is no number was passed" ;; *) ok "only a number is passed" ;; esac
printf '#!/usr/bin/env bash\necho "$*" >> "%s/own-uv.log"\n' "$TMP" > "$TMP/own-uv"; chmod +x "$TMP/own-uv"
: > "$TMP/uv.log"; YMIR_VOICE_UV="$TMP/own-uv" install_with 0 0 >/dev/null
{ grep -q '^pip install ' "$TMP/own-uv.log" 2>/dev/null && [ ! -s "$TMP/uv.log" ]; } && ok "YMIR_VOICE_UV names the installer" || bad "own uv was not used"

grep -rq 'test_voice_door_old_card.sh' "$ROOT/bin/gates/checks.d" && ok "the gate runs this test" || bad "not seated in bin/gates/checks.d"

printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/engine"; chmod +x "$TMP/engine"
dry=$(YMIR_HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/config" YMIR_VOICE_HEAD_MODEL=test-head YMIR_DESK_ROLE=server \
      YMIR_VOICE_BIN="$TMP/engine" YMIR_VOICE_GPU=off YMIR_VOICE_DRY=1 bash "$DOOR" host --now 2>&1)
case "$dry" in *"--device cpu stt_device=cpu"*) ok "GPU=off pins the engine to the CPU on a seat with no desk" ;; *) bad "GPU=off" "$dry" ;; esac

printf '\n%s\n' "$([ "$fail" -eq 0 ] && echo "all $pass passed" || echo "$fail failed of $((pass + fail))")"
[ "$fail" -eq 0 ]
