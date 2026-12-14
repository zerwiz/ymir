#!/usr/bin/env bash
# test_voice_door_old_card.sh — the voice door on a card older than Volta, and a one-off head (plan 423 point 9).
#
#   1. The ear's compute type is what the card can do: no float16 means int8_float32.
#   2. A card below compute capability 7.5 gets the torch build that has its kernels; a newer card is left alone.
#   3. YMIR_VOICE_GPU=off pins the whole engine to the CPU, on any seat.
#   4. A head named in the environment reaches the head proxy; a typed key never goes on its command line.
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
RODD_HEAD_ONLINE_MODEL=m1 RODD_HEAD_API_KEY=typed-secret
export RODD_HEAD_ONLINE_MODEL RODD_HEAD_API_KEY
raise_head_proxy
grep -qx -- '--setenv=RODD_HEAD_ONLINE_MODEL=m1' "$TMP/argv" && ok "a one-off head reaches the proxy" || bad "proxy env"
grep -q typed-secret "$TMP/argv" && bad "the typed key is on a command line" || ok "the typed key stays off the command line"
unset RODD_HEAD_ONLINE_MODEL RODD_HEAD_API_KEY

printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/engine"; chmod +x "$TMP/engine"
dry=$(YMIR_HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/config" YMIR_VOICE_HEAD_MODEL=test-head YMIR_DESK_ROLE=server \
      YMIR_VOICE_BIN="$TMP/engine" YMIR_VOICE_GPU=off YMIR_VOICE_DRY=1 bash "$DOOR" host --now 2>&1)
case "$dry" in *"--device cpu stt_device=cpu"*) ok "GPU=off pins the engine to the CPU on a seat with no desk" ;; *) bad "GPU=off" "$dry" ;; esac

printf '\n%s\n' "$([ "$fail" -eq 0 ] && echo "all $pass passed" || echo "$fail failed of $((pass + fail))")"
[ "$fail" -eq 0 ]
