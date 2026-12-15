#!/usr/bin/env bash
# test_gate_timing.sh — the gate time budget (plan 445 item 4): a gate over 70% of the limit is named, and becomes a P-row.
#
# Hermetic: temp timing files, a stub problem door and a stub gh. No home, network or real register.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/gates/timing.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }

printf 'fast\t1000\nslow\t2100000\nedge\t1890000\n' >"$T/times"   # 1s, 2100s, 1890s of 2700s (70% = 1890s)
out="$(bash "$DOOR" report --file "$T/times" --limit 2700 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "report exits 1 when a gate is over the line" || bad "report rc $rc" "$out"
printf '%s' "$out" | grep -q '"slow","2100.0","2700","SLOW' && ok "the over-limit gate is named SLOW" || bad "slow gate not named" "$out"
printf '%s' "$out" | grep -q '"edge","1890.0","2700","ok"' && ok "a gate exactly at 70% is not over" || bad "70% boundary wrong" "$out"
printf 'fast\t1000\n' >"$T/fast"
bash "$DOOR" check --file "$T/fast" --limit 2700 >/dev/null 2>&1 && ok "check exits 0 when every gate is inside budget" || bad "check failed on fast gates"
printf 'slow\t2100000\n' >"$T/slow1"
out="$(bash "$DOOR" check --file "$T/slow1" --limit 2700 2>&1)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'slow gate: slow' && ok "check names the slow gate on stderr" || bad "check slow rc $rc" "$out"

# the P-row leg: one add for the slow gate, none for a gate already open
cat >"$T/problem.sh" <<STUB
#!/usr/bin/env bash
case "\$1" in
  path) printf '%s\\n' "$T/register.md" ;;
  add) printf '%s\\n' "\$*" >>"$T/adds"; printf 'filed P-9001\\n' ;;
esac
STUB
chmod +x "$T/problem.sh"
: >"$T/register.md"; : >"$T/adds"
PROBLEM_DOOR="$T/problem.sh" bash "$DOOR" file --file "$T/slow1" --project ymir --owner t --where test >/dev/null 2>&1
[ "$(wc -l <"$T/adds" | tr -d ' ')" = 1 ] && grep -q 'slow gate slow' "$T/adds" && ok "a slow gate files one P-row naming the gate" || bad "no P-row filed" "$(cat "$T/adds")"
printf '  "P-9001","2026-12-15","test","slow gate slow ran 2100.0s — over 70%% of the 2700s whole-tree limit (plan 445)","e","o","open","445","none"\n' >"$T/register.md"
: >"$T/adds"
PROBLEM_DOOR="$T/problem.sh" bash "$DOOR" file --file "$T/slow1" --project ymir --owner t --where test >/dev/null 2>&1
[ ! -s "$T/adds" ] && ok "an already-open slow-gate row is not filed twice" || bad "duplicate P-row" "$(cat "$T/adds")"

out="$(bash "$DOOR" --version)"; [ "$out" = "1.0.0" ] && ok "--version answers" || bad "--version" "$out"
[ "$fail" = 0 ] && printf 'test_gate_timing: %s passed\n' "$pass"
exit "$fail"
