#!/usr/bin/env bash
# test_main_red_prow.sh — a red main becomes ONE P-row, and closes when the issue closes (plan 445 item 2).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/forge/issue-prow.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; pass=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
cat >"$T/problem.sh" <<STUB
#!/usr/bin/env bash
case "\$1" in
  path) printf '%s\\n' "$T/register.md" ;;
  add) printf '%s\\n' "\$*" >>"$T/log"; printf 'filed P-9100\\n' ;;
  move) printf '%s\\n' "\$*" >>"$T/log" ;;
esac
STUB
chmod +x "$T/problem.sh"
: >"$T/register.md"; : >"$T/log"
export ISSUE_PROW_DOOR="$T/problem.sh"

out="$(bash "$DOOR" --label main-red --issue 42 --title 'main is red: weave' --state open --repo zerwiz/ymir --owner kvasir --where whynot 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'P-9100' && ok "an open main-red issue files one P-row" || bad "no P-row filed (rc $rc)" "$out"
grep -q 'add ymir .*--what main is red: main is red: weave (issue #42)' "$T/log" && ok "the row names the issue and the failing gate" || bad "row text wrong" "$(cat "$T/log")"
grep -q -- '--plan 445' "$T/log" && ok "the row names plan 445" || bad "plan not named" "$(cat "$T/log")"

printf '  "P-9100","2026-12-15","whynot","main is red: main is red: weave (issue #42)","ev","kvasir","open","445","none"\n' >"$T/register.md"
: >"$T/log"
bash "$DOOR" --label main-red --issue 42 --title 'main is red: weave' --state open --repo zerwiz/ymir --owner kvasir >/dev/null 2>&1
[ ! -s "$T/log" ] && ok "an already-open P-row for the same issue is not filed twice" || bad "duplicate P-row" "$(cat "$T/log")"

bash "$DOOR" --label main-red --issue 42 --title 'main is red: weave' --state closed --repo zerwiz/ymir >/dev/null 2>&1
grep -q 'move ymir P-9100 .*--state fixed' "$T/log" && ok "when the issue closes, the P-row moves to fixed" || bad "row not closed" "$(cat "$T/log")"

# gate-budget carries its own words
: >"$T/register.md"; : >"$T/log"
bash "$DOOR" --label gate-budget --issue 9 --title 'slow gate: weaver' --state open --owner kvasir >/dev/null 2>&1
grep -q 'slow gate: slow gate: weaver (issue #9)' "$T/log" && ok "a gate-budget issue files a slow-gate P-row" || bad "gate-budget row wrong" "$(cat "$T/log")"

[ "$fail" = 0 ] && printf 'test_main_red_prow: %s passed\n' "$pass"
exit "$fail"
