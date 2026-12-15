#!/usr/bin/env bash
# test_send_collapse.sh — a loud source gets ONE collapse line an hour, and the next line carries the count.
# Every event past the eighth used to print the collapse line: about 60 wakes in five minutes. Usage: no arguments.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/state" "$T/home/hodd/memory" "$T/shim"
printf '#!/bin/sh\nexit 0\n' >"$T/shim/notify-send"; cp "$T/shim/notify-send" "$T/shim/omarchy-notification-send"; chmod +x "$T/shim/"*
send() {  # <key> — fenced: a temp home, quiet hours (no desktop), no owner road, no telegram, no vault
  env -u BROKK_STATE_OVERRIDE -u YMIR_STATE_DIR -u BROKK_RUNES_FILE -u BROKK_RUNES_LOCK -u BROKK_RUNES_DIR -u YMIR_NOTIFY_INNER \
    PATH="$T/shim:$PATH" HOME="$T" YMIR_HOME="$T/home" BROKK_HOME="$T/home" \
    YMIR_NOTIFY_HOUR=03 YMIR_NOTIFY_OWNER_ROAD=0 YMIR_NOTIFY_VAULT=0 YMIR_NOTIFY_HOST=host-a \
    timeout 120 bash "$ROOT/bin/notify/send.sh" --source garmr --severity MEDIUM --no-telegram \
    --key "garmr:title:$1" --message "finding $1"
}
pass=0; fail=0
t() { if [ "$2" = "$3" ]; then printf '  ok   %s\n' "$1"; pass=$((pass+1)); else printf '  FAIL %s (got %s, want %s)\n' "$1" "$2" "$3"; fail=$((fail+1)); fi; }
queue="$T/home/state/.wake-queue"
for i in $(seq 1 50); do send "$i" >>"$T/out" 2>&1 || echo "rc $?" >>"$T/out"; done
t "50 events make exactly one collapse line" "$(grep -c 'more than 8 garmr events' "$queue")" 1
t "8 lines and the collapse line are all the arm hears" "$(wc -l <"$queue" | tr -d ' ')" 9
t "the other 41 are collapsed" "$(grep -c '"collapsed","garmr"' "$T/out")" 41
t "no send failed" "$(grep -c '^rc ' "$T/out")" 0
t "a collapsed event is still in the record" "$(grep -c 'suppressed (collapsed' "$T/home/hodd/memory/runes_audit.md")" 41
# an hour later the window is open again: the next line carries what the collapse swallowed
python3 - "$T/home/state/notify/state.json" <<'PY'
import json, sys
p = sys.argv[1]; s = json.load(open(p))
s["seen"] = {k: v - 3700 for k, v in s["seen"].items()}
s["counts"] = {k: [t - 3700 for t in v] for k, v in s["counts"].items()}
json.dump(s, open(p, "w"))
PY
send 51 >/dev/null 2>&1
t "the next line is said" "$(tail -n1 "$queue" | grep -c 'finding 51')" 1
t "it carries the count" "$(grep -c '41× more garmr events were collapsed' "$T/home/hodd/memory/runes_audit.md")" 1
# a second loud hour: one collapse line again
for i in $(seq 100 120); do send "$i" >/dev/null 2>&1; done
t "a second loud hour adds one more collapse line" "$(grep -c 'more than 8 garmr events' "$queue")" 2
printf 'send-collapse: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
