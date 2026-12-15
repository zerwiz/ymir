#!/usr/bin/env bash
# A line in an arm's room must reach Rödd's seat by itself (2026-12-15): the watcher keeps one notice per
# new line, never its words, and `tell --to rodd` is a road into that room.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'kill "${TB:-0}" 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s — %s\n' "$1" "${2:-}"; }
export YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" RODD_ARM_LEASE="$T/state/.arm.lease"
mkdir -p "$T/home/state" "$T/state/rodd"
printf 'pid=%s gen=1 mode=test role=claude session=1 heartbeat=%s state=%s\n' "$$" "$(date +%s)" "$T/state" >"$RODD_ARM_LEASE"
room="$T/state/rodd/room.jsonl"
printf '{"ts": 100, "from": "old", "text": "history"}\n' >"$room"

# the toolbox follows the room through the real door and serves notices
port=$((20000 + RANDOM % 20000))
python3 "$ROOT/bin/voice/voice-toolbox.py" --port "$port" >"$T/toolbox.log" 2>&1 & TB=$!
for _ in $(seq 50); do curl -s "127.0.0.1:$port/health" >/dev/null 2>&1 && break; sleep 0.1; done
wake() { curl -s "127.0.0.1:$port/wake${1:-}"; }
first="$(wake)"
case "$first" in '{"events": []}') ok "history is quiet on first follow" ;; *) bad "history is quiet on first follow" "$first" ;; esac
sleep 1.5
out="$(bash "$ROOT/bin/voice/rodd-arm.sh" tell --to rodd --from "agent test" "SECRETWORD the build is green" 2>&1)"
case "$out" in *'"tell","yes","rodd"'*) ok "tell --to rodd writes the room" ;; *) bad "tell --to rodd writes the room" "$out" ;; esac
[ ! -s "$T/state/.wake-queue" ] && ok "a line for Rödd does not wake the arm" || bad "a line for Rödd does not wake the arm"
got=""; for _ in $(seq 30); do got="$(wake)"; case "$got" in *'"from": "agent test'*) break ;; esac; sleep 0.2; done
case "$got" in *'"from": "agent test'*) ok "the notice arrives within seconds" ;; *) bad "the notice arrives within seconds" "$got" ;; esac
case "$got" in *SECRETWORD*) bad "a notice carries no words" "$got" ;; *) ok "a notice carries no words" ;; esac
[ "$(wake)" = "$got" ] && ok "a notice stays until acknowledged" || bad "a notice stays until acknowledged"
seq_no="$(printf '%s' "$got" | python3 -c 'import json,sys; print(json.load(sys.stdin)["events"][-1]["seq"])')"
[ "$(wake "?ack=$seq_no")" = '{"events": []}' ] && ok "an ack clears it" || bad "an ack clears it"
printf '{"ts": %s, "from": "Nanna", "text": "hold: taken"}\n' "$(date +%s)" >>"$room"
sleep 1; [ "$(wake)" = '{"events": []}' ] && ok "her own lines do not wake her" || bad "her own lines do not wake her"
refused="$(curl -s -X POST "127.0.0.1:$port/tool" -d '{"name":"talk_to_arm","arguments":{"text":"x"},"woken":true}')"
case "$refused" in *'Refused: a wake started'*) ok "a woken turn cannot act" ;; *) bad "a woken turn cannot act" "$refused" ;; esac
[ ! -s "$T/state/.wake-queue" ] && ok "and nothing was handed over" || bad "and nothing was handed over"

printf 'rodd-wake: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
