#!/usr/bin/env bash
# test_fleet_view.sh — the fleet in one read (plan 386, phase 4): every part answers or is said unread, never dropped.
# Hermetic: a temp home and state, a stand-in herdr. Usage: test_fleet_view.sh · Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }
mkdir -p "$T/bin" "$T/home/state" "$T/home/hodd/identity"
cat >"$T/bin/herdr" <<'H'
#!/usr/bin/env bash
echo '{"result":{"agents":[{"pane_id":"w1:p1","agent":"pi","agent_status":"working","terminal_title_stripped":"forging \"the hinge\""}]}}'
H
chmod +x "$T/bin/herdr"
V="$ROOT/bin/fleet/fleet-view.sh"
echo "test_fleet_view"
out="$(PATH="$T/bin:$PATH" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" timeout 60 bash "$V" 2>&1)"
for s in "== MACHINES ==" "== WORKERS ON THIS MACHINE ==" "== SHARED JOBS ==" "== STUCK =="; do
  printf '%s' "$out" | grep -qF "$s" || bad "section $s is missing" "$out"
done; ok "the four sections are always there"
printf '%s' "$out" | grep -q '"w1:p1","pi","working","forging '"'"'the hinge'"'"'"' && ok "this machine's workers are listed, one row each" || bad "worker row" "$out"
mkdir -p "$T/noherdr"; for b in bash python3 git timeout date stat sed grep head tail cut tr cat env hostname nproc df uname awk sort; do p="$(command -v "$b")" && ln -sf "$p" "$T/noherdr/$b"; done
out="$(PATH="$T/noherdr" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" timeout 60 bash "$V" 2>&1)"
printf '%s' "$out" | grep -q 'unread: herdr is not on this machine' && ok "no herdr is said as unread, not left out" || bad "no herdr" "$out"
out="$(PATH="$T/bin:$PATH" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" timeout 60 bash "$V" --json 2>&1)"
printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert set(d)=={"machines","workers_here","shared_jobs","stuck"}' \
  && ok "--json is one object with the four parts" || bad "--json" "$out"
bash "$V" --nope >/dev/null 2>&1; [ $? = 2 ] && ok "an unknown option is usage (exit 2)" || bad "usage exit"
printf 'test_fleet_view: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
