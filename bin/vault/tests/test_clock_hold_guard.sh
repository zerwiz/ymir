#!/usr/bin/env bash
# test_clock_hold_guard.sh — the home clock names a held head with its cause and path, and tells the arm once
# (plan 442, item 5).
#
#   bash bin/vault/tests/test_clock_hold_guard.sh
# Exit: 0 every case holds · 1 a case failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
rc=0
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; rc=1; }
who() { git -C "$1" config user.name tester; git -C "$1" config user.email tester@example.org; git -C "$1" config commit.gpgsign false; }

git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/home" 2>/dev/null; who "$T/home"
mkdir -p "$T/home/hodd"
for n in 1 2 3 4 5; do printf 'v%s\n' "$n" >"$T/home/hodd/f$n.md"; done
git -C "$T/home" add hodd
git -C "$T/home" commit -qm base
git -C "$T/home" push -q origin HEAD:main
for n in 1 2 3 4 5; do printf 'changed%s\n' "$n" >"$T/home/hodd/f$n.md"; done
TOOL="$T/tell.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s/told.log"\n' "$T" >"$TOOL"; chmod +x "$TOOL"

run() { YMIR_HOME="$T/home" HOME_SYNC_HOLD_N=3 HOME_SYNC_ARM_TELL="$TOOL" bash "$ROOT/bin/vault/home-sync-clock.sh" 2>&1; }
out="$(run)"; got=$?
[ "$got" -eq 3 ] && ok "the clock holds" || bad "expected exit 3, got $got: $out"
head1="$(printf '%s\n' "$out" | head -1)"
case "$head1" in
  held,dirty=5,threshold=3,cause=too-many-uncommitted-files,path=hodd/*) ok "the head names the cause, threshold and path" ;;
  *) bad "the head did not name cause and path: $head1" ;;
esac
[ "$(grep -c . "$T/told.log" 2>/dev/null || echo 0)" = 1 ] && ok "the arm is told once" || bad "the arm was told $(grep -c . "$T/told.log" 2>/dev/null || echo 0) times"
run >/dev/null 2>&1 || true
[ "$(grep -c . "$T/told.log" 2>/dev/null || echo 0)" = 1 ] && ok "a second held pass tells nobody again" || bad "the arm was told again"
exit "$rc"
