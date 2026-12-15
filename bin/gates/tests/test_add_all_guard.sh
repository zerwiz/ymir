#!/usr/bin/env bash
# test_add_all_guard.sh — plan 440 item 2: a bare `git add -A`/`-a` in a non-test bin/ script is refused.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
G="$ROOT/bin/gates/guards/add-all-guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

mk() {
  local d="$T/$1"; git init -q -b work "$d"; mkdir -p "$d/.pi" "$d/RULES" "$d/bin/records" "$d/bin/records/tests"
  printf 'seed\n' >"$d/README.md"; git -C "$d" add README.md; git -C "$d" commit -qm seed --no-verify
  printf '%s' "$d"
}
R="$(mk clean)"
printf '#!/usr/bin/env bash\ngit add -A -- "$1"\n' >"$R/bin/records/rescue.sh"
bash "$G" --repo "$R" >/dev/null 2>&1 && ok "a pathspec'd git add -A -- path passes" || bad "safe add -A refused"

R="$(mk bare)"
printf '#!/usr/bin/env bash\ngit add -A\n' >"$R/bin/records/rescue.sh"
git -C "$R" add bin/records/rescue.sh; git -C "$R" commit -qm rescue --no-verify
out="$(bash "$G" --repo "$R" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a bare git add -A is refused" || bad "bare -A rc=$rc: $out"
printf '%s' "$out" | grep -q 'rescue.sh:2' && ok "the refusal names file and line" || bad "finding location missing: $out"

R="$(mk lower)"
printf '#!/usr/bin/env bash\ngit add -a -f;\n' >"$R/bin/records/rescue.sh"
git -C "$R" add bin/records/rescue.sh; git -C "$R" commit -qm rescue --no-verify
bash "$G" --repo "$R" >/dev/null 2>&1; [ $? = 1 ] && ok "a bare lowercase git add -a is refused" || bad "bare -a not refused"

R="$(mk tests)"
printf '#!/usr/bin/env bash\ngit add -A\n' >"$R/bin/records/tests/test_fixture.sh"
git -C "$R" add bin/records/tests/test_fixture.sh; git -C "$R" commit -qm fixture --no-verify
bash "$G" --repo "$R" >/dev/null 2>&1 && ok "a test fixture may stage its own tree" || bad "test fixture refused"

R="$(mk comment)"
printf '#!/usr/bin/env bash\n# never git add -A without paths\necho ok\n' >"$R/bin/records/rescue.sh"
git -C "$R" add bin/records/rescue.sh; git -C "$R" commit -qm rescue --no-verify
bash "$G" --repo "$R" >/dev/null 2>&1 && ok "a comment naming the pattern is not a finding" || bad "comment refused"

printf 'test_add_all_guard: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
