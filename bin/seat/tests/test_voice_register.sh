#!/usr/bin/env bash
# test_voice_register.sh — plan 330: the register is resolved by one ladder, and a house-voice draft for a
# client, or a house-voice report about code, is refused by name. A fixture home; nothing is sent.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
R="$ROOT/bin/seat/voice-register.sh"; G="$ROOT/bin/gates/guards/register-guard.sh"
pass=0; fail=0
ok() { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2-}"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home/ymirhome"; mkdir -p "$YMIR_HOME/config"
is() { local want="$1"; shift; local got; got="$(bash "$R" --plain "$@" 2>&1)"
  [ "$got" = "$want" ] && ok "$* -> $want" || bad "$* -> $want" "$got"; }

is plain --person anyone                                          # no store: the shipped default
cat >"$YMIR_HOME/config/voice.yaml" <<'Y'
default: plain
people: { ann: house }
channels: { telegram: terse, documents: plain }
subjects: { docs: teaching }
clients: [ "@client.example", "buyer@other.example" ]
Y
is house --person ann
is plain --person bo
is terse --person ann --channel telegram
is teaching --person ann --channel telegram --subject docs        # subject over channel
is technical --person ann --channel telegram --subject code       # code, for everyone
is business --person ann --subject business
is business --person ann --to "Kim <kim@client.example>"          # the reader outranks the sender
is business --person ann --channel telegram --to buyer@other.example
is technical --person ann --subject code --to kim@client.example
out="$(bash "$R" --person ann --channel telegram)"
case "$out" in *'"terse","channel telegram"'*) ok "it says why" ;; *) bad "it says why" "$out" ;; esac

printf 'The well remembers, and the forge is warm.\n' >"$T/house.txt"
printf 'The memory store is running. Next: your review by Thursday.\n' >"$T/biz.txt"
printf 'Run this:\n```\nbin/x --hoard  # the well\n```\nThe test passes.\n' >"$T/code.txt"
refused() { local name="$1"; shift; local out; if out="$(bash "$G" "$@" 2>&1)"; then bad "$name" "passed: $out"; else
  case "$out" in *"$WANT"*) ok "$name" ;; *) bad "$name" "$out" ;; esac; fi; }
passes() { local name="$1"; shift; local out; out="$(bash "$G" "$@" 2>&1)" && ok "$name" || bad "$name" "$out"; }
WANT=business refused "a client draft in the house voice is refused" --to kim@client.example "$T/house.txt"
out="$(bash "$G" --to kim@client.example "$T/house.txt" 2>&1)"
case "$out" in *kim@*) bad "the refusal never quotes the address" "$out" ;; *) ok "the refusal never quotes the address" ;; esac
passes "a client draft in business passes" --to kim@client.example "$T/biz.txt"
passes "the house voice to someone who is no client passes" --to friend@home.example "$T/house.txt"
WANT=technical refused "a code report in the house voice is refused" --subject code "$T/house.txt"
passes "words inside a code block are data, not voice" --subject code "$T/code.txt"
printf 'You delve.\n' | bash "$G" --subject code - >/dev/null 2>&1 && bad "reads stdin" || ok "reads stdin"
printf 'voice-register: %d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
