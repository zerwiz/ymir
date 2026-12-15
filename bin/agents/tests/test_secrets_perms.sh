#!/usr/bin/env bash
# test_secrets_perms.sh — plan 440 item 3 (P-0183): Eir's secrets-perms surface fails on a
# group/world-readable gate, home or seat config file that carries a key-shaped string.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
EIR="$ROOT/bin/agents/eir-doctor.sh"
SCAN="$ROOT/bin/ward/secrets_perms.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

H="$T/home"; mkdir -p "$H/config" "$H/hodd/secrets" "$T/seat/.pi/agent" "$T/seat/.claude" "$T/seat/gimle/gate/config"
export HOME="$T/seat" YMIR_HOME="$H"
# run the real Eir with our throwaway home/seat
run() { YMIR_HOME="$H" HOME="$T/seat" YMIR_EIR_ROLES="" bash "$EIR" check 2>&1; }

# a clean 600 file and a readable 644 file with no key-shaped value both pass
printf 'client_secret: super-secret-value-123456\n' >"$H/config/gimle.yaml"; chmod 600 "$H/config/gimle.yaml"
printf 'server_name: example.org\n' >"$H/config/plain.yaml"; chmod 644 "$H/config/plain.yaml"
out="$(YMIR_HOME="$H" HOME="$T/seat" python3 "$SCAN" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a 600 secret and a readable plain file pass" || bad "clean scan rc=$rc: $out"

# the gate config becomes world-readable and carries a key-shaped value
printf 'clients:\n  - client_id: affine\n    client_secret: "this-is-the-planted-secret-value"\n' >"$T/seat/gimle/gate/config/configuration.yml"
chmod 644 "$T/seat/gimle/gate/config/configuration.yml"
out="$(YMIR_HOME="$H" HOME="$T/seat" python3 "$SCAN" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a readable gate config with a key-shaped value is a fault" || bad "gate config rc=$rc: $out"
case "$out" in *this-is-the-planted-secret-value*) bad "the scanner printed the secret value" ;; *) ok "the scanner never prints the value" ;; esac
out="$(run)"; rc=$?
[ "$rc" = 1 ] && ok "Eir check exits 1 with the surface broken" || bad "Eir check rc=$rc"
printf '%s' "$out" | grep -q '"secrets-perms","broken"' && ok "Eir names the secrets-perms surface" || bad "surface row missing: $out"
printf '%s' "$out" | grep -q '"secrets-perms","broken","[^"]' && ok "the broken row carries a reason" || bad "broken row without reason"

# a home secret readable to the group is also a fault
KEY="AK""IA""EXAMPLEAAAAAAAAAAAA"
printf 'AWS_KEY=%s\n' "$KEY" >"$H/hodd/secrets/platform.env"; chmod 644 "$H/hodd/secrets/platform.env"
out="$(YMIR_HOME="$H" HOME="$T/seat" python3 "$SCAN" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a readable home secret with a key shape is a fault" || bad "home secret rc=$rc: $out"

# tightening the modes clears the surface
chmod 600 "$T/seat/gimle/gate/config/configuration.yml" "$H/hodd/secrets/platform.env"
out="$(YMIR_HOME="$H" HOME="$T/seat" python3 "$SCAN" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "fixed modes clear the scan" || bad "after chmod rc=$rc: $out"
out="$(run)"
printf '%s' "$out" | grep -q '"secrets-perms","ok"' && ok "Eir says the surface is ok" || bad "surface did not clear: $out"

printf 'test_secrets_perms: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
