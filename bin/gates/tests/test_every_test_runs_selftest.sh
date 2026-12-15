#!/usr/bin/env bash
# test_every_test_runs_selftest.sh — the meta-test itself bites (plan 445 item 1).
#
# A planted tree: one gate owning test_ok.sh, one legacy test_bad.sh. It proves:
#   · a clean tree passes
#   · a NEW test no gate runs is refused (UNLISTED)
#   · a test owned by two gates is refused (owned by 2 gates)
#   · a legacy line added since the base list is refused (only shrinks)
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
META="$HERE/test_every_test_runs.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; pass=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }

R="$T/tree"; mkdir -p "$R/bin/gates/checks.d"
: >"$R/test_ok.sh"; : >"$R/test_bad.sh"
cat >"$R/bin/gates/checks.d/0010-one.sh" <<'G'
gate one "runs the listed test" bash "$ROOT/test_ok.sh"
G
printf 'test_bad.sh\n' >"$R/legacy.txt"
run() { EVERY_TEST_ROOT="$R" EVERY_TEST_LEGACY="$R/legacy.txt" EVERY_TEST_BASE=no-such-ref bash "$META" 2>&1; }

out="$(run)"; rc=$?
[ "$rc" = 0 ] && ok "a clean tree passes" || bad "clean tree failed" "$out"

: >"$R/test_new.sh"
out="$(run)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'UNLISTED test: test_new.sh' && ok "a new test no gate runs is refused by name" || bad "unlisted test not refused" "$out"
rm -f "$R/test_new.sh"

cat >"$R/bin/gates/checks.d/0020-two.sh" <<'G'
gate two "also runs the same test" bash "$ROOT/test_ok.sh"
G
out="$(run)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'owned by 2 gates: test_ok.sh' && ok "a test in two gates is refused" || bad "double ownership not refused" "$out"
rm -f "$R/bin/gates/checks.d/0020-two.sh"

# legacy list may only shrink: a base list that does not carry test_bad.sh refuses it as added
printf '# empty\n' >"$T/base-legacy.txt"
printf 'test_bad.sh\n' >"$R/legacy.txt"
sed "s|EVERY_TEST_BASE=no-such-ref|EVERY_TEST_BASE=fake|" /dev/null >/dev/null 2>&1 || true
# create a tiny git repo whose base commit holds the old list, then change the working list
git -C "$R" init -q; git -C "$R" config user.email t@e.test; git -C "$R" config user.name t
mkdir -p "$R/bin/gates/tests"; printf '# empty\n' >"$R/bin/gates/tests/ungated-tests.txt"
git -C "$R" add -A >/dev/null; git -C "$R" commit -qm base
: >"$R/test_bad.sh"; printf 'test_bad.sh\n' >"$R/bin/gates/tests/ungated-tests.txt"
out="$(EVERY_TEST_ROOT="$R" EVERY_TEST_LEGACY="$R/legacy.txt" EVERY_TEST_BASE=HEAD bash "$META" 2>&1)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'ungated-tests.txt line added: test_bad.sh' && ok "a line added to the legacy list is refused" || bad "added legacy line not refused" "$out"

[ "$fail" = 0 ] && printf 'test_every_test_runs_selftest: %s passed\n' "$pass"
exit "$fail"
