#!/usr/bin/env bash
# test_unnamed_wide_bind.sh — plan 440 item 4: a new wide bind not declared in declared-ports.txt is a RED ward.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
AUDIT="$ROOT/bin/ward/security-audit.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

F="$T/fixtures"; mkdir -p "$F"
cat >"$F/ss.out" <<'EOF'
State  Recv-Q Send-Q Local Address:Port  Peer Address:Port Process
LISTEN 0      4096         0.0.0.0:9999       0.0.0.0:*     users:(("python3",pid=1,fd=6))
EOF
printf 'DEFAULT_INPUT_POLICY="DROP"\n' >"$F/ufw-default.out"
printf 'passwordauthentication no\npermitrootlogin prohibit-password\n' >"$F/sshd-T.out"
printf 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIexamplekey test\n' >"$F/authz.out"
printf 'lynis\n' >"$F/watchers.out"
printf '\n' >"$F/docker.out"

out="$(YMIR_HOME="$T/home" bash "$AUDIT" check --fixtures "$F" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "an unnamed wide bind exits 1 (red)" || bad "unnamed wide bind exit $rc"
printf '%s' "$out" | grep -q '"HIGH","an unnamed wide bind"' && ok "the unnamed wide bind is HIGH" || bad "unnamed wide bind severity: $out"

mkdir -p "$T/home/config"
printf '9999 the test fixture door, deliberate\n' >"$T/home/config/declared-ports.txt"
out="$(YMIR_HOME="$T/home" bash "$AUDIT" check --fixtures "$F" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a declared wide bind is not red" || bad "declared wide bind exit $rc"
printf '%s' "$out" | grep -q 'security-audit-notes' && ok "the declared bind is stated as a note" || bad "declared bind note missing: $out"

printf 'test_unnamed_wide_bind: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
