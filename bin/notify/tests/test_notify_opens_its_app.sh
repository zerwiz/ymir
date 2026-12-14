#!/usr/bin/env bash
# test_notify_opens_its_app.sh — every house notification opens the app it came from, and a
# placeholder address is never a click (the Gimlé notification address, 2026-12-14).
#
# Measured before this proof: a clicked house toast opened the template's placeholder Gimlé host,
# because the home's config/gimle.env was the template copied as it stood and the toast's default
# target is Gimlé's front. These proofs fail on that code and hold on the mended door.
#
# Nothing is opened and no toast is shown: `--dry-run`, `vet`, `app-target` and `resolve` answer
# without touching the desktop. The placeholder hosts are assembled from words, never written whole.
#
#   bash bin/notify/tests/test_notify_opens_its_app.sh
# Exit: 0 every proof held · 1 a proof failed.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
DOOR="$ROOT/bin/notify/open-target.sh"
SEND="$ROOT/bin/notify/send.sh"

FAILED=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s%s\n' "$1" "${2:+ — $2}"; FAILED=1; }

TMP="$(mktemp -d)"; PID=""
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT

EX="example"
PLACEHOLDER="https://gimle.$EX.org"
REAL="https://gimle.test"
mkdir -p "$TMP/home/config" "$TMP/home/state"
export YMIR_HOME="$TMP/home"
export YMIR_OPEN_TARGET_DRY=1
export YMIR_HLIDSKJALF_PORT=9          # the local gate is down unless a proof raises one
unset YMIR_GIMLE_URL

printf 'a placeholder Gimlé address is refused, and named\n'
printf 'YMIR_GIMLE_URL="%s"\n' "$PLACEHOLDER" >"$TMP/home/config/gimle.env"
out="$("$DOOR" resolve gimle desk 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "a placeholder in config/gimle.env gives no Gimlé (exit 4)" || fail "the placeholder resolved, exit $rc" "$out"
case "$out" in *"example address"*) pass "the refusal names the example address" ;; *) fail "the refusal is silent" "$out" ;; esac
out="$(YMIR_GIMLE_URL="https://desk.$EX.com" "$DOOR" resolve gimle / 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "a placeholder in YMIR_GIMLE_URL is refused too, under any example name" || fail "env placeholder resolved, exit $rc" "$out"
out="$("$DOOR" toast --title "Digest" --dry-run 2>&1)"
case "$out" in *"$EX.org"*"click=/"*|*"click=$DOOR gimle"*) fail "the toast's click lands on the placeholder" "$out" ;; *) pass "a toast never clicks through to the placeholder" ;; esac

printf 'a placeholder target is refused at send time\n'
"$DOOR" vet "pr:https://code.$EX.org/o/r/pull/1" >/dev/null 2>&1; rc=$?
[ "$rc" = 4 ] && pass "vet refuses an example.org url" || fail "vet let it through, exit $rc" ""
"$DOOR" vet "gimle:/desk" >/dev/null 2>&1 && pass "vet passes a real kind" || fail "vet refused a real kind" ""
"$DOOR" vet "smoke:signal" >/dev/null 2>&1; rc=$?
[ "$rc" = 4 ] && pass "vet refuses an unknown kind" || fail "vet took an unknown kind, exit $rc" ""
out="$("$DOOR" toast --title "Needs you" --target "pr:https://code.$EX.org/o/r/pull/1" --dry-run 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "a toast whose target is a placeholder is refused (exit 4)" || fail "it was sent, exit $rc" "$out"
out="$(YMIR_HOME="$TMP/home" "$SEND" --source engine --severity MEDIUM --message "proof line" \
  --target "pr:https://code.$EX.org/o/r/pull/1" --dry-run --no-telegram 2>&1)"; rc=$?
[ "$rc" = 2 ] && pass "send.sh refuses a placeholder target (exit 2)" || fail "send.sh took it, exit $rc" "$out"
case "$out" in *"refused"*) pass "and says why" ;; *) fail "the refusal is not named" "$out" ;; esac

printf 'every notification opens the app it came from\n'
rm -f "$TMP/home/config/gimle.env"
out="$("$DOOR" toast --title "Digest" --body x --dry-run 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "a toast with no working target is refused (exit 4), never drawn dead" || fail "a dead toast was sent, exit $rc" "$out"
case "$out" in *"must open the app it came from"*) pass "the refusal names the law" ;; *) fail "unnamed refusal" "$out" ;; esac
out="$("$DOOR" toast --title "Digest" --target "file:$TMP/gone.md" --dry-run 2>&1)"; rc=$?
[ "$rc" = 4 ] && pass "a toast whose target vanished is refused" || fail "a missing target was sent, exit $rc" "$out"
out="$(YMIR_GIMLE_URL="$REAL" "$DOOR" app-target Snotra 2>&1)"
[ "$out" = "yl:snotra" ] && pass "Snotra's toast opens Snotra's page in the hall" || fail "wrong app target" "$out"
out="$(YMIR_GIMLE_URL="$REAL" "$DOOR" app-target Gimlé 2>&1)"
[ "$out" = "gimle:/" ] && pass "Gimlé's toast opens Gimlé" || fail "wrong app target" "$out"
out="$(YMIR_GIMLE_URL="$REAL" "$DOOR" toast --app Ymir --title "Digest" --dry-run 2>&1)"; rc=$?
case "$rc:$out" in "0:"*"click=$DOOR gimle"*) pass "a house toast with a real Gimlé opens Gimlé" ;; *) fail "no Gimlé click" "$rc $out" ;; esac

# the local seat: a gate stand-in, so a seat with no Gimlé opens its own hall
GATE_PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"
( cd "$TMP" && exec python3 -m http.server --bind 127.0.0.1 "$GATE_PORT" >/dev/null 2>&1 ) &
PID=$!
for _ in $(seq 1 60); do curl -s -m 1 -o /dev/null "http://127.0.0.1:$GATE_PORT/" && break; sleep 0.05; done
printf 'YMIR_GIMLE_URL="%s"\n' "$PLACEHOLDER" >"$TMP/home/config/gimle.env"
out="$(YMIR_HLIDSKJALF_PORT="$GATE_PORT" "$DOOR" toast --title "Digest" --dry-run 2>/dev/null)"; rc=$?
case "$rc:$out" in "0:"*"target=yl:fleet"*"click=$DOOR yl fleet"*) pass "with only a placeholder Gimlé, the toast opens the local seat" ;; *) fail "not the local seat" "$rc $out" ;; esac

printf 'the template never hands a seat a live placeholder\n'
if grep -qE '^[[:space:]]*(export[[:space:]]+)?YMIR_GIMLE_URL=' "$ROOT/.agents/config/gimle.env.example"; then
  fail "gimle.env.example sets YMIR_GIMLE_URL; a copy would carry the placeholder" ""
else
  pass "gimle.env.example leaves the address to be set"
fi

printf '\n'
[ "$FAILED" = 0 ] && { printf 'notify-opens-its-app: every proof held\n'; exit 0; }
printf 'notify-opens-its-app: a proof FAILED\n'; exit 1
