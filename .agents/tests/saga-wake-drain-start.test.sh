#!/usr/bin/env bash
# saga-wake-drain.sh start — the session start drains what was owed, and drops only what it SHOWED.
#
# Measured 2026-11-19: 31 wakes sat in the queue for two days because the session start only counted them. The
# start then presented them, wrote them to the ledger and acknowledged all 31 after showing eight — which is how a
# backlog is eaten unread. Plan 425: the start acknowledges exactly the wakes it printed WHOLE; the rest stay queued.
# Fenced state: never the operator's queue.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DOOR="$ROOT/bin/time/saga-wake-drain.sh"
pass=0; fail=0
ok() { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2-}"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export BROKK_STATE_OVERRIDE="$T/state" BROKK_MACHINE_STATE_DIR="$T/machine"
mkdir -p "$BROKK_STATE_OVERRIDE" "$BROKK_MACHINE_STATE_DIR"
Q="$BROKK_STATE_OVERRIDE/.wake-queue"

for i in $(seq 1 31); do printf '17950%05d\t%s\tsignal\tprobe-%s\tsynthetic wake %s\n' "$i" "$i" "$i" "$i" >>"$Q"; done

out="$(bash "$DOOR" start 2>&1)"; rc=$?
L="$BROKK_STATE_OVERRIDE/wake-ledger.log"
[ "$rc" = 0 ] && ok "start exits 0" || bad "start exits 0" "rc=$rc"
case "$out" in *"drain: 31 wake(s) were owed at session start"*) ok "the drain line names what was owed" ;;
  *) bad "the drain line names what was owed" "$(printf '%s' "$out" | head -3)" ;; esac
[ "$(printf '%s\n' "$out" | grep -c '^WAKE .*\[id w[0-9a-f]*\]$')" = 8 ] && ok "eight wakes are shown whole, each with its id" \
  || bad "eight wakes are shown whole" "$(printf '%s\n' "$out" | grep -c '^WAKE ')"
case "$out" in *"… and 23 more, still queued"*) ok "the remainder is named as still queued" ;; *) bad "the remainder is named as still queued" "$out" ;; esac
case "$out" in *"wake queue after the drain: 23 pending"*) ok "only the shown wakes were dropped" ;; *) bad "only the shown wakes were dropped" "$out" ;; esac
[ "$(awk 'END{print NR}' "$Q")" = 23 ] && ok "23 wakes are still queued, not eaten" || bad "23 wakes are still queued" "$(wc -l <"$Q")"
[ "$(grep -c '^WAKE ' "$L")" = 31 ] && ok "every presented wake is in the ledger" || bad "every presented wake is in the ledger" "$(grep -c '^WAKE ' "$L" 2>/dev/null)"
[ "$(grep -c '^ACKED ' "$L")" = 8 ] && ok "every acked wake is in the ledger whole" || bad "every acked wake is in the ledger whole" "$(grep -c '^ACKED ' "$L" 2>/dev/null)"

# a second start shows the NEXT eight and takes nothing it did not show; the ledger only grows
cp "$L" "$T/ledger.before"
out="$(bash "$DOOR" start 2>&1)"
case "$out" in *"wake queue after the drain: 15 pending"*) ok "a second start takes the next eight, no more" ;; *) bad "a second start takes the next eight" "$out" ;; esac
[ "$(head -c "$(wc -c <"$T/ledger.before")" "$L" | cmp - "$T/ledger.before" >/dev/null && echo same)" = same ] \
  && ok "the ledger is never rewritten, only grown" || bad "the ledger is never rewritten"

# a missing queue is REPORTED, never read as "0 pending" (plan 425)
mv "$Q" "$T/q.aside"
out="$(bash "$DOOR" start 2>&1)"
case "$out" in *"wake queue: MISSING"*) ok "a missing queue is named as missing" ;; *) bad "a missing queue is named as missing" "$out" ;; esac
case "$out" in *"0 pending"*) bad "a missing queue is never called 0 pending" "$out" ;; *) ok "a missing queue is never called 0 pending" ;; esac
mv "$T/q.aside" "$Q"

# A wake that lands AFTER the presentation is never eaten by the ack (the ack race).
printf '1795099999\t99\tsignal\tlate\ta late wake\n' >"$Q"
bash "$DOOR" drain >/dev/null 2>&1
printf '1795100000\t100\tsignal\tlater\tan even later wake\n' >>"$Q"
bash "$DOOR" ack >/dev/null 2>&1
grep -q 'an even later wake' "$Q" && ok "a wake after the presentation survives the ack" || bad "a wake after the presentation survives the ack" "$(cat "$Q" 2>/dev/null)"

printf 'saga-wake-drain-start: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
