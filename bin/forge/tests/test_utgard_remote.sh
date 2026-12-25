#!/usr/bin/env bash
# test_utgard_remote.sh — the far door (utgard-remote.sh): a fake ssh, a fake fleet registry.
# The real fleet, the real hosts and the real containers are never touched.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/forge/utgard-remote.sh"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/fakehome/hodd/data" "$T/bin"
cat >"$T/fakehome/hodd/data/fleet.json" <<J
{"hosts":{"builder":{"builds":true},"heart":{"builds":false},"hand":{"builds":false}}}
J
export YMIR_HOME="$T/fakehome"
export LOG="$T/ssh.log"; : >"$LOG"
cat >"$T/bin/ssh" <<'S'
#!/usr/bin/env bash
# the last argument is the remote command line (the door passes it as one string)
RN="${!#}"
printf 'ssh %s\n' "$RN" >>"$LOG"
[ "${UNREACHABLE:-0}" = 1 ] && exit 255
case "$RN" in
  *"docker run"*) echo "container-id-fake" ;;
  *"docker exec"*) cmd="${RN#*sh -lc }"; eval "sh -c $cmd" ;;
  *) exit 0 ;;
esac
S
chmod +x "$T/bin/ssh"
export PATH="$T/bin:$PATH"

out="$(bash "$DOOR" --version 2>&1)"; grep -q '^utgard-remote ' <<<"$out" && good "--version answers" || bad "--version answers" "$out"

bash "$DOOR" heart --run x --image img -- true >/dev/null 2>&1; rc=$?
[ "$rc" = 3 ] && good "refuses a heart (builds: false)" || bad "refuses a heart (builds: false)" "rc=$rc"
bash "$DOOR" nowhere --run x --image img -- true >/dev/null 2>&1; rc=$?
[ "$rc" = 3 ] && good "refuses a host not in the registry" || bad "refuses a host not in the registry" "rc=$rc"

bash "$DOOR" builder --run demo1 --image img --ttl 1h -- 'echo hi' >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && good "run on a build host exits 0" || bad "run on a build host exits 0" "rc=$rc"
grep -q -- '--label utgard.run=demo1' "$LOG" && good "the container is labelled utgard.run" || bad "the container is labelled utgard.run"
grep -q -- '--label utgard.ttl=1h' "$LOG" && good "the container is labelled utgard.ttl" || bad "the container is labelled utgard.ttl"
grep -q -- 'docker rm -f utgard-demo1' "$LOG" && good "success removes the container" || bad "success removes the container"

: >"$LOG"
bash "$DOOR" builder --run demo2 --image img -- 'exit 7' >/dev/null 2>&1; rc=$?
[ "$rc" = 7 ] && good "a failing run returns its exit code" || bad "a failing run returns its exit code" "rc=$rc"
grep -q -- 'docker rm -f utgard-demo2' "$LOG" && bad "failure KEEPS the container" || good "failure KEEPS the container"

bash "$DOOR" builder --cleanup-check >/dev/null 2>&1 && good "cleanup-check passes when the fake ssh prints nothing" || bad "cleanup-check passes"
out="$(UNREACHABLE=1 bash "$DOOR" builder --cleanup-check 2>&1)"; rc=$?
[ "$rc" != 0 ] && ! grep -q '^  clean$' <<<"$out" && good "cleanup-check does not report clean on an unreachable host" \
  || bad "cleanup-check does not report clean on an unreachable host" "rc=$rc $out"
printf 'ok=%s fail=%s\n' "$ok" "$fail"
[ "$fail" = 0 ]
