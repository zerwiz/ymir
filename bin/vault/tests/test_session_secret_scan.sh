#!/usr/bin/env bash
# test_session_secret_scan.sh — plan 440 item 1: secret-guard --session-scan catches a secret that
# reached a transcript or a scratch file, never prints the value, and passes a clean session.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SG="$ROOT/bin/gates/guards/secret-guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

H="$T/home"; mkdir -p "$H/hodd/secrets"
FAKE="planted-fake-$$-not-a-secret-value"
printf 'FAKE_TOKEN=%s\n' "$FAKE" >"$H/hodd/secrets/platform.env"
export YMIR_HOME="$H"
TR="$T/transcripts"; SC="$T/scratch"; mkdir -p "$TR" "$SC"
printf 'clean transcript\n' >"$TR/clean.jsonl"

bash "$SG" --session-scan --home "$H" --transcript-dir "$TR" --scratch-dir "$SC" >/dev/null 2>&1 \
  && ok "a clean transcript and scratch dir pass" || bad "clean session refused"

printf 'tool output: %s\n' "$FAKE" >"$TR/session.jsonl"
out="$(bash "$SG" --session-scan --home "$H" --transcript-file "$TR/session.jsonl" --scratch-dir "$SC" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a value from the home secret shelf in a transcript is caught" || bad "transcript secret rc=$rc"
case "$out" in *"$FAKE"*) bad "the scanner printed the secret value" ;; *) ok "the scanner never prints the value" ;; esac
printf '%s' "$out" | grep -q 'session.jsonl' && ok "the hit names the transcript file" || bad "hit path missing: $out"

rm -f "$TR/session.jsonl"
printf '%s\n' "$FAKE" >"$SC/notes.txt"
out="$(bash "$SG" --session-scan --home "$H" --transcript-dir "$TR" --scratch-dir "$SC" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a value in a scratch file is caught" || bad "scratch secret rc=$rc"
printf '%s' "$out" | grep -q 'notes.txt' && ok "the hit names the scratch file" || bad "scratch path missing: $out"

# a key-shaped token in a transcript is caught even with no home secret shelf
rm -rf "$H/hodd/secrets"; rm -f "$SC/notes.txt"
K="AKIA""IOSFODNN7EXAMPLE"
printf 'token %s\n' "$K" >"$TR/token.jsonl"
bash "$SG" --session-scan --home "$H" --transcript-dir "$TR" --scratch-dir "$SC" >/dev/null 2>&1
[ $? = 1 ] && ok "a key-shaped token in a transcript is caught" || bad "key-shaped token not caught"

# the hook itself reads the payload's transcript_path and logs a hit without blocking
HOOK="$ROOT/.claude/hooks/session-end-secret.sh"
printf '{"transcript_path":"%s"}\n' "$TR/token.jsonl" | \
  YMIR_ROOT="$ROOT" YMIR_HOME="$H" YMIR_STATE_DIR="$T/state" TMPDIR="$SC" bash "$HOOK" >/dev/null 2>&1
rc=$?
[ "$rc" = 0 ] && ok "the SessionEnd hook never blocks the session" || bad "hook rc=$rc"
grep -q 'secret-shaped\|found' "$T/state/secret-scan.log" 2>/dev/null && ok "the hook logs the hit in the seat state" || bad "hook log missing"

printf 'test_session_secret_scan: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
