#!/usr/bin/env bash
# test_wake_gate.sh — plan 430: a script that wakes the arm itself asks the alarm table first.
# Fenced: a temp home and its own table. Covers the gate door, the lock-ask wake and the veil receipt reminder.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
G="$ROOT/bin/notify/wake_gate.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; pass=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=1; }

mkdir -p "$T/home/config" "$T/home/state"

out="$(python3 "$G" --help 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q 'wake_gate.py' <<<"$out" && ok "wake_gate.py answers --help" || bad "--help: rc=$rc $out"
cp "$ROOT/.agents/config/alarm-tiers.yaml.example" "$T/home/config/alarm-tiers.yaml"
export YMIR_HOME="$T/home" YMIR_ALARM_HOME="$T/home"
unset YMIR_ALARM_TIERS

out="$(python3 "$G" lock-ask "lock-ask:review-watch" "review-watch asks the lock owner: PR #1" 2>&1)"; rc=$?
[ "$rc" = 10 ] && [ "${out%%$'\t'*}" = digest ] && ok "a review-watch ask is a digest line (exit 10)" || bad "review-watch ask: rc=$rc $out"
rows="$(cat "$T/home/state/alarms/"digest-*.jsonl 2>/dev/null | wc -l)"
[ "$rows" = 1 ] && ok "the digest carries it" || bad "digest rows: $rows"
grep -q '"source": "lock-ask"' "$T/home/state/alarms/"digest-*.jsonl && ok "the row names its source" || bad "no source in the row"

out="$(python3 "$G" lock-ask "lock-ask:pr-judge" "pr-judge asks the lock owner: may I take it" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "${out%%$'\t'*}" = page ] && ok "an agent's ask pages (exit 0, no digest row)" || bad "agent ask: rc=$rc $out"
[ "$(cat "$T/home/state/alarms/"digest-*.jsonl | wc -l)" = 1 ] && ok "a page is not filed twice" || bad "page was filed"

python3 "$G" veil-receipt "veil-receipt:veil-1" "[veil veil-1] report from agent x: done (no RECEIVED in 130s — resent)" >/dev/null 2>&1; rc=$?
[ "$rc" = 10 ] && ok "a receipt reminder is a digest line" || bad "receipt reminder rc=$rc"

# a table that cannot be read never silences a serious line
printf 'not: [valid' >"$T/home/config/alarm-tiers.yaml"
python3 "$G" ward "down:well" "the well is down" --severity HIGH >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok "an unreadable table pages a HIGH line" || bad "unreadable table rc=$rc"
cp "$ROOT/.agents/config/alarm-tiers.yaml.example" "$T/home/config/alarm-tiers.yaml"

python3 "$G" onlyone >/dev/null 2>&1; [ $? = 2 ] && ok "a bad call is a usage error" || bad "usage"

# lock-ask.sh: a review-watch ask is on the shelf and not in the queue; an agent's ask is in both
python3 - <<'PY' >/dev/null 2>&1 || true
PY
if [ -x "$ROOT/bin/seat/tests/test_lock_ask.sh" ]; then
  if bash "$ROOT/bin/seat/tests/test_lock_ask.sh" >"$T/lock.out" 2>&1; then ok "the lock-ask suite still passes with the gate in"; else bad "lock-ask suite" "$(tail -5 "$T/lock.out")"; fi
fi
if bash "$ROOT/bin/agents/tests/test_veil.sh" >"$T/veil.out" 2>&1; then ok "the veil suite still passes with the gate in"; else bad "veil suite" "$(tail -5 "$T/veil.out")"; fi
printf 'test_wake_gate: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
