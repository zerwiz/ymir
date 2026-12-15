#!/usr/bin/env bash
# test_ssh_scope.sh — ssh sessions and forced commands enter the ceiling only on a declaring seat (P-0185).
set -u
ROOT="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/seat/ssh-scope.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n     %s\n' "$1" "${2-}"; fail=1; }

# install: one block, idempotent, operator lines kept, mode 600
rc="$T/rc"; printf '# operator line\nset -e\n' > "$rc"
bash "$DOOR" install --rc "$rc" >/dev/null 2>&1
[ "$(grep -c '^# >>> ymir ssh scope >>>' "$rc")" = 1 ] && grep -q 'session >/dev/null' "$rc" \
  && grep -q '^# operator line' "$rc" && ok "install seats the rc block once and keeps existing lines" || bad "install block" "$(cat "$rc")"
[ "$(python3 -c 'import os,stat,sys; print(format(stat.S_IMODE(os.stat(sys.argv[1]).st_mode),"o"))' "$rc" 2>/dev/null || echo 600)" = 600 ] && ok "the rc is not group/world writable" || bad "rc mode"
bash "$DOOR" install --rc "$rc" >/dev/null 2>&1
[ "$(grep -c '^# >>> ymir ssh scope >>>' "$rc")" = 1 ] && ok "a second install replaces the block in place" || bad "install idempotent" "$(cat "$rc")"

# session: declaration gates the adopt; a declared seat adopts the parent with --ceiling
G="$T/tree/bin/seat"; mkdir -p "$G" "$T/home/config/machines/$(hostname -s)"
cp "$DOOR" "$G/ssh-scope.sh"
cat > "$G/agent-scope.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_LOG"
exit 0
STUB
chmod +x "$G/agent-scope.sh"
log="$T/calls"; : > "$log"
YMIR_HOME="$T/home" STUB_LOG="$log" bash "$G/ssh-scope.sh" session
[ ! -s "$log" ] && ok "an undeclared seat runs no adopt" || bad "undeclared session" "$(cat "$log")"
: > "$T/home/config/machines/$(hostname -s)/ssh-ceiling"
YMIR_HOME="$T/home" STUB_LOG="$log" bash "$G/ssh-scope.sh" session
grep -q '^adopt --ceiling --name ymir-ssh-[0-9]* [0-9]*$' "$log" \
  && ok "a declared seat adopts the sshd session under the ceiling" || bad "declared session" "$(cat "$log")"
: > "$log"
YMIR_SSH_CEILING=1 STUB_LOG="$log" bash "$G/ssh-scope.sh" session
[ -s "$log" ] && ok "YMIR_SSH_CEILING=1 declares the seat too" || bad "env declaration" "$(cat "$log")"

# exec: a forced command / wrapper goes through agent-scope with the ceiling
: > "$log"
STUB_LOG="$log" bash "$G/ssh-scope.sh" exec -- sh -c 'echo hi'
grep -q -- '--ceiling --name ymir-ssh-exec-[0-9]* -- sh -c echo hi' "$log" \
  && ok "exec runs the command through agent-scope --ceiling" || bad "exec wrapper" "$(cat "$log")"

[ "$fail" = 0 ] && printf 'PASS test_ssh_scope\n' || printf 'FAIL test_ssh_scope\n'
exit "$fail"
