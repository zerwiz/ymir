#!/usr/bin/env bash
# test_ear_json.sh — the ear answers in JSON, takes a language hint and a model path, and keeps off the card on --cpu.
#
# WHY (plan 259 §15.9 track D, errand bilskirnir-hands): Bilskirnir's composer dictation ran its own whisper-cli, a
# second speech stack beside Rödd's ear. It now calls bin/voice/ear.sh, so the ear must hand back the words in a
# form a program reads safely (quotes and commas included), honour the composer's language, and take the model
# the hall names.
#
# A fake whisper-cli stands in for the engine: it prints the arguments it was given as the "words", so each claim is
# read from what the ear passed, never from a model.
#
# Usage: test_ear_json.sh
# Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
EAR="$ROOT/bin/voice/ear.sh"

T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

mkdir -p "$T/models"
: > "$T/models/ggml-small.en.bin"; : > "$T/models/ggml-small.bin"; : > "$T/clip.wav"
cat > "$T/whisper-cli" <<'SH'
#!/usr/bin/env bash
# prints a line the ear must escape, then the arguments it was given
printf '[00:00.000 --> 00:01.000] a timestamp line the ear drops\n' >&2
printf 'He said "yes", then left. args: %s\n' "$*"
SH
chmod +x "$T/whisper-cli"
run() { SNOTRA_WHISPER_BIN="$T/whisper-cli" HOME="$T/home" bash "$EAR" "$@"; }
field() { python3 -c 'import json,sys; print(json.loads(sys.stdin.read())[sys.argv[1]])' "$1"; }

out=$(run "$T/clip.wav" --model "$T/models/ggml-small.en.bin" --json)
if [ "$(printf '%s' "$out" | field engine 2>/dev/null)" = "whisper-cli" ]; then ok "--json gives one JSON object on the binary road"; else bad "--json gives one JSON object" "$out"; fi
text=$(printf '%s' "$out" | field text 2>/dev/null)
case "$text" in 'He said "yes", then left.'*) ok "quotes and commas survive in the words";; *) bad "quotes and commas survive" "$text";; esac
[ "$(printf '%s' "$out" | field model)" = "small.en" ] && ok "a model path is named by its model" || bad "a model path is named by its model" "$out"
case "$text" in *"-l "*) bad "an English-only model is given no language" "$text";; *) ok "an English-only model is given no language";; esac

out=$(run "$T/clip.wav" --model "$T/models/ggml-small.bin" --language sv --cpu --json)
text=$(printf '%s' "$out" | field text)
case "$text" in *"-l sv"*) ok "a language hint reaches a multilingual model";; *) bad "a language hint reaches a multilingual model" "$text";; esac
case "$text" in *"-ng"*) ok "--cpu keeps whisper off the card";; *) bad "--cpu keeps whisper off the card" "$text";; esac
[ "$(printf '%s' "$out" | field language)" = "sv" ] && ok "the language is said back" || bad "the language is said back" "$out"

out=$(run "$T/clip.wav" --model "$T/models/ggml-small.bin" --language 'sv;touch-x' --json)
case "$(printf '%s' "$out" | field text)" in *"-l "*) bad "a hint that is not two letters is dropped" "$out";; *) ok "a hint that is not two letters is dropped";; esac

out=$(run "$T/clip.wav" --model "$T/models/ggml-small.en.bin")
case "$out" in 'ear[3]{engine,model,text}:'*) ok "without --json the table is unchanged";; *) bad "without --json the table is unchanged" "$out";; esac

run "$T/missing.wav" --json >/dev/null 2>&1; [ $? -eq 2 ] && ok "a missing file is a usage error (2)" || bad "a missing file is a usage error (2)"

printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
