#!/usr/bin/env bash
# test_pi_auth_check.sh — pi-auth-check.sh names each provider's credential without printing it, and
# tells a refused key from a gateway that answered 503. A fake pi stands in for the real one.
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CHECK="$ROOT/bin/pi/pi-auth-check.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  ok   $1"; }
bad() { fail=$((fail+1)); echo "  FAIL $1"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (want [$3], got [$2])"; fi; }
has() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else bad "$1 (no [$3] in: $2)"; fi; }
hasnt() { if grep -qF -- "$3" <<<"$2"; then bad "$1 ([$3] was printed)"; else ok "$1"; fi; }

SECRET="sk-test-THISKEYMUSTNEVERBEPRINTED0123456789"
future=$(( ($(date +%s) + 86400) * 1000 )); past=$(( ($(date +%s) - 86400) * 1000 ))
cat >"$T/auth.json" <<EOF
{ "gateway": {"type": "api_key", "key": "$SECRET"},
  "blank":   {"type": "api_key", "key": ""},
  "signin":  {"type": "oauth", "access": "$SECRET", "refresh": "r-$SECRET", "expires": $future},
  "lapsed":  {"type": "oauth", "access": "$SECRET", "expires": $past} }
EOF
chmod 600 "$T/auth.json"
echo '{"defaultProvider":"gateway","defaultModel":"fast-1"}' >"$T/settings.json"
echo '{"providers":{"local":{"baseUrl":"http://127.0.0.1:1/v1","models":[]}}}' >"$T/models.json"
cat >"$T/pi" <<'EOF'
#!/usr/bin/env bash
echo "$*" >"$FAKE_ARGS"
printf '%s\n' "$FAKE_SAY"; exit "${FAKE_RC:-0}"
EOF
chmod 755 "$T/pi"
export PI_AUTH_JSON="$T/auth.json" PI_SETTINGS_JSON="$T/settings.json" PI_MODELS_JSON="$T/models.json"
export PI_BIN="$T/pi" FAKE_ARGS="$T/args"
run() { out="$(bash "$CHECK" "$@" 2>&1)"; rc=$?; }

echo "the reading"
run
eq    "a set key reads ok (exit 0)"         "$rc" "0"
has   "the default model is named"          "$out" "model: gateway/fast-1"
has   "the default provider is starred"     "$out" "* gateway: api_key · set"
has   "an empty key is named empty"         "$out" "blank: api_key · empty"
has   "a live sign-in reads signed in"      "$out" "signin: oauth · signed in"
has   "a lapsed sign-in reads expired"      "$out" "lapsed: oauth · expired, no refresh token"
has   "a keyless local server is named"     "$out" "local: models.json · no key"
has   "the file mode is shown"              "$out" "auth file: mode 600"
hasnt "the key is never printed"            "$out" "$SECRET"
hasnt "no part of the key is printed"       "$out" "MUSTNEVER"
run --model blank/x;  eq "an empty key for the model exits 4"     "$rc" "4"; has "and says MISSING" "$out" "credential: MISSING"
run --model lapsed/x; eq "a lapsed sign-in with no refresh exits 4" "$rc" "4"
run --model nobody/x; eq "a provider with no entry exits 4"        "$rc" "4"
run --model signin/x; eq "a live sign-in exits 0"                  "$rc" "0"
chmod 644 "$T/auth.json"; run; has "a file others can read is flagged" "$out" "chmod 600"; chmod 600 "$T/auth.json"
PI_AUTH_JSON="$T/none.json" bash "$CHECK" >/dev/null 2>&1; eq "no auth file exits 3" "$?" "3"
run --bogus; eq "an unknown argument exits 2" "$rc" "2"

echo "the probe"
FAKE_SAY="OK" run --probe
eq  "an answer exits 0"                       "$rc" "0"
has "and says ok"                             "$out" "probe: ok — gateway/fast-1 answered"
has "the probe calls the default model alone" "$(cat "$T/args")" "-p --no-session -ne --model gateway/fast-1"
FAKE_RC=1 FAKE_SAY='Error: 503 {"type":"server_error","message":"Inference admission is unavailable"}' run --probe
eq  "an admission 503 exits 6"                "$rc" "6"
has "and is named the gateway's, not the key's" "$out" "provider-unavailable"
FAKE_RC=1 FAKE_SAY='{"type":"server_error","message":"Account authentication is unavailable"}' run --probe
eq  "an account-authentication outage exits 6" "$rc" "6"
FAKE_RC=1 FAKE_SAY="Error: 401 Unauthorized: invalid api key $SECRET" run --probe
eq    "a refused key exits 5"                 "$rc" "5"
has   "and is named key-refused"              "$out" "key-refused"
hasnt "a key the provider echoes is blotted"  "$out" "MUSTNEVER"
FAKE_RC=1 FAKE_SAY="something else broke" run --probe
eq  "any other failure exits 7"               "$rc" "7"
FAKE_SAY="OK" run --probe --model blank/x
eq  "no probe is made without a credential"   "$rc" "4"
PI_BIN="$T/no-pi" FAKE_SAY=OK run --probe; eq "an absent pi exits 3" "$rc" "3"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
