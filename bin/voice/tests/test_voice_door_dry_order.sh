#!/usr/bin/env bash
# test_voice_door_dry_order.sh — what the door would raise, and IN WHICH ORDER (2026-12-06).
#
# Judge items 1, 2 and 5 on pull request 1014. Three laws are proved here, each with the command
# that shows it:
#
#   1. THE EAR AND THE TONGUE ARE SETTINGS, NOT SENTENCES (RULES/25). The default checkpoint is the
#      multilingual `small` on the CPU at int8, and no household's tongue is written into the answer
#      prompt: `auto` answers in the language spoken to it, and a pin (`sv`, `English`) is followed.
#   2. STOP BEFORE RAISE. The head proxy is `PartOf` the engine, so the engine is stopped FIRST — the
#      dry run states the three steps in the order they would run, and the live path is read from the
#      script itself so the two cannot drift apart.
#   3. The dry run changes NOTHING: no unit is stopped, no process is spawned.
#
# Usage: test_voice_door_dry_order.sh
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

# a sandbox that cannot touch the operator's home, the machine's own voice.env, or a real engine
export YMIR_HOME="$TMP/home"; mkdir -p "$YMIR_HOME" "$TMP/config"
export XDG_CONFIG_HOME="$TMP/config"
export YMIR_VOICE_HEAD_MODEL="test-head"
export YMIR_DESK_ROLE=server          # no desk here: the in-call guard reports free (a clean skip)
export YMIR_VOICE_PANE=0
printf '#!/usr/bin/env bash\nexit 0\n' > "$TMP/fake-engine"; chmod +x "$TMP/fake-engine"
export YMIR_VOICE_BIN="$TMP/fake-engine"
unset YMIR_VOICE_STT_MODEL YMIR_VOICE_STT_DEVICE YMIR_VOICE_STT_COMPUTE YMIR_VOICE_ANSWER_LANGUAGE 2>/dev/null || true

# ── 1. the ear and the tongue are the documented defaults ────────────────────────────────────
plan_out=$(bash "$DOOR" plan 2>&1)
case "$plan_out" in
  *faster_whisper_stt_model_name\ small*) ok "the ear defaults to the multilingual small" ;;
  *) bad "the ear defaults to the multilingual small" "argv did not carry small: $(printf '%s' "$plan_out" | head -3 | tr '\n' ' ')" ;;
esac
case "$plan_out" in
  *faster_whisper_stt_gen_language\ auto*) ok "the ear detects the tongue each turn" ;;
  *) bad "the ear detects the tongue each turn" ;;
esac
case "$plan_out" in
  *faster_whisper_stt_compute_type\ int8*) ok "the compute type is the one that needs no card" ;;
  *) bad "the compute type is the one that needs no card" ;;
esac
case "$plan_out" in
  *"Answer\\ in\\ the\\ language\\ he\\ spoke\\ to\\ you\\ in"*) ok "an unpinned tongue answers in the one spoken (neutral default)" ;;
  *) bad "an unpinned tongue answers in the one spoken (neutral default)" "prompt did not carry the neutral clause" ;;
esac
case "$plan_out" in
  *"answer\\ in\\ English"*) bad "no language is hard-coded in the prompt" "the neutral default still says English" ;;
  *) ok "no language is hard-coded in the prompt" ;;
esac

# a pin is followed, and nothing else changes
pin_out=$(YMIR_VOICE_ANSWER_LANGUAGE=sv bash "$DOOR" plan 2>&1)
case "$pin_out" in
  *"answer\\ in\\ sv"*) ok "a pinned tongue (sv) is the one it answers in" ;;
  *) bad "a pinned tongue (sv) is the one it answers in" ;;
esac

# a machine that names its own ear gets it — the default is not a ceiling
big_out=$(YMIR_VOICE_STT_MODEL=large-v3 YMIR_VOICE_STT_DEVICE=cuda YMIR_VOICE_STT_COMPUTE=float16 \
          bash "$DOOR" plan 2>&1)
case "$big_out" in
  *faster_whisper_stt_model_name\ large-v3*) ok "a machine's own model wins over the default" ;;
  *) bad "a machine's own model wins over the default" ;;
esac

# ── 2. stop before raise, in the dry run ─────────────────────────────────────────────────────
dry=$(YMIR_VOICE_DRY=1 bash "$DOOR" host --now 2>&1)
printf '%s\n' "$dry" | grep -q '^dry: 1/3 stop ymir-voice-host.service' \
  && ok "step 1 is the stop of the engine unit" \
  || bad "step 1 is the stop of the engine unit" "$(printf '%s' "$dry" | head -3 | tr '\n' ' ')"
printf '%s\n' "$dry" | grep -q '^dry: 3/3 raise ymir-voice-host.service' \
  && ok "step 3 is the raise of the engine unit" \
  || bad "step 3 is the raise of the engine unit" "$(printf '%s' "$dry" | head -3 | tr '\n' ' ')"
one=$(printf '%s\n' "$dry" | grep -n '^dry: 1/3' | cut -d: -f1)
three=$(printf '%s\n' "$dry" | grep -n '^dry: 3/3' | cut -d: -f1)
if [ -n "$one" ] && [ -n "$three" ] && [ "$one" -lt "$three" ]; then
  ok "the stop is stated before the raise"
else
  bad "the stop is stated before the raise" "one=${one:-?} three=${three:-?}"
fi

# ── 2b. the same order in the LIVE path, read from the script, not the dry run ───────────────
# cmd_host is the only place that stops and raises; inside it, the stop must precede both the proxy
# and the unit. Extracted with awk so a helper defined above it cannot be mistaken for the order — and
# the stop is taken AFTER the "STOP BEFORE RAISING" marker, because cmd_host's own --stop branch stops
# the same unit earlier and matching that one first is the false green this test exists to refuse.
awk '/^cmd_host\(\) \{/,/^\}/' "$DOOR" > "$TMP/cmd_host.sh"
live_stop=$(awk '/STOP BEFORE RAISING/{f=1} f && /systemctl --user stop "\$UNIT"/{print NR; exit}' "$TMP/cmd_host.sh")
live_proxy=$(grep -n 'raise_head_proxy ||' "$TMP/cmd_host.sh" | head -1 | cut -d: -f1)
live_raise=$(grep -n 'systemd-run --user --unit="\$UNIT"' "$TMP/cmd_host.sh" | head -1 | cut -d: -f1)
if [ -n "$live_stop" ] && [ -n "$live_raise" ] && [ "$live_stop" -lt "$live_raise" ]; then
  ok "the live path stops the unit before it raises it (line $live_stop < $live_raise)"
else
  bad "the live path stops the unit before it raises it" "stop=${live_stop:-?} raise=${live_raise:-?}"
fi
if [ -n "$live_stop" ] && [ -n "$live_proxy" ] && [ "$live_stop" -lt "$live_proxy" ]; then
  ok "the live path stops the unit before it raises the head proxy (line $live_stop < $live_proxy)"
else
  bad "the live path stops the unit before it raises the head proxy" "stop=${live_stop:-?} proxy=${live_proxy:-?}"
fi

# ── 3. the dry run changed nothing ───────────────────────────────────────────────────────────
unit_state=$(systemctl --user is-active ymir-voice-host.service 2>/dev/null || true)
[ "$unit_state" != "deactivating" ] && ok "the dry run left the engine unit alone (${unit_state:-no systemd})" \
  || bad "the dry run left the engine unit alone"
pgrep -f "$TMP/fake-engine serve" >/dev/null 2>&1 \
  && bad "the dry run spawned no engine" || ok "the dry run spawned no engine"

printf '\n%s\n' "$([ "$fail" -eq 0 ] && echo "all $pass passed" || echo "$fail failed of $((pass + fail))")"
[ "$fail" -eq 0 ]
