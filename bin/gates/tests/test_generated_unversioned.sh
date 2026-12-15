#!/usr/bin/env bash
# test_generated_unversioned.sh — generated registers are built at release, never committed by a PR (plan 443).
#
# Proves: the pre-commit guard unstages an added/modified generated file and leaves ordinary files staged;
# a one-time removal from tracking (D) is allowed; no-delete-guard treats a generated register leaving
# version control as a move to the build, not a Rule 11 deletion; and the repo's attributes mark the set
# linguist-generated.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
ok()  { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }

mkdir -p "$T/bin/gates" "$T/.pi" "$T/RULES" "$T/.githooks"
cp "$ROOT/.githooks/generated-guard.sh" "$ROOT/.githooks/pre-commit" "$T/.githooks/"
cp "$ROOT/bin/no-delete-guard.sh" "$T/bin/"
chmod +x "$T/.githooks/generated-guard.sh"
g() { git -C "$T" -c core.hooksPath=/dev/null -c user.email=t@example.org -c user.name=t "$@"; }
git -C "$T" init -q -b main .
printf 'base\n' > "$T/docs.md"
mkdir -p "$T/bin/gates" "$T/.githooks" "$T/docs"
printf 'generated base\n' > "$T/bin/gates/INDEX.md"
g add docs.md bin/gates/INDEX.md .githooks/generated-guard.sh
g commit -qm base

# 1. the staged guard unstages an added/modified generated file, keeps ordinary files
printf 'generated change\n' >> "$T/bin/gates/INDEX.md"
printf 'ordinary\n' > "$T/docs/a.md"
g add bin/gates/INDEX.md docs/a.md
out="$(cd "$T" && bash .githooks/generated-guard.sh --staged 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "the staged guard exits 0" || bad "staged guard exited $rc: $out"
if g diff --cached --name-only | grep -qx 'bin/gates/INDEX.md'; then bad "generated file stayed staged"; else ok "a generated file is unstaged"; fi
if g diff --cached --name-only | grep -qx 'docs/a.md'; then ok "an ordinary file stays staged"; else bad "an ordinary file was unstaged"; fi
g reset -q

# 2. a one-time removal from tracking (D) is allowed by both the generated guard and no-delete-guard
g rm -q --cached bin/gates/INDEX.md
out="$(cd "$T" && bash .githooks/generated-guard.sh --staged 2>&1)"; rc=$?
if [ "$rc" = 0 ] && g diff --cached --name-only | grep -qx 'bin/gates/INDEX.md'; then
  ok "untracking a generated file stays staged"
else
  bad "untracking a generated file was unstaged ($rc): $out"
fi
out="$(cd "$T" && bash bin/no-delete-guard.sh --staged 2>&1)"; rc=$?
case "$out" in *clear*) ok "no-delete-guard sees a generated register leaving version control as built, not deleted" ;; *) bad "no-delete-guard refused generated untracking: $out" ;; esac

# 3. --check passes with no generated path tracked; fails if one is tracked again
out="$(cd "$T" && bash .githooks/generated-guard.sh --check --base main 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a branch untracking generated files passes --check" || bad "--check refused untracking ($rc): $out"
g commit -qm "untrack generated"
printf 'forced\n' > "$T/bin/gates/INDEX.md"
g add -f bin/gates/INDEX.md
g commit -qm "re-add generated"
out="$(cd "$T" && bash .githooks/generated-guard.sh --check --base HEAD~1 2>&1)"; rc=$?
[ "$rc" != 0 ] && case "$out" in *bin/gates/INDEX.md*) true ;; *) false ;; esac \
  && ok "--check refuses a generated file added to the tree" || bad "--check missed a tracked generated file ($rc): $out"

# the hand-written nested template is not a generated register
mkdir -p "$T/bin/collab/kit/docs/templates"
printf 'template\n' > "$T/bin/collab/kit/docs/templates/INDEX.md"
g add -f bin/collab/kit/docs/templates/INDEX.md
out="$(cd "$T" && bash .githooks/generated-guard.sh --staged 2>&1)"; rc=$?
if g diff --cached --name-only | grep -qx 'bin/collab/kit/docs/templates/INDEX.md'; then
  ok "a hand-written nested template INDEX.md is not treated as generated"
else
  bad "the nested collab template was unstaged ($rc): $out"
fi
g reset -q
g commit -qm "template untouched" >/dev/null 2>&1 || true

# 4. the pre-commit hook carries the guard and the attributes mark the registers
grep -q 'generated-guard.sh' "$ROOT/.githooks/pre-commit" && ok "the pre-commit hook calls the generated guard" || bad "pre-commit does not call the generated guard"
grep -q 'bin/\*/INDEX.md merge=regenerate linguist-generated=true' "$ROOT/.gitattributes" && ok ".gitattributes marks generated indexes linguist-generated" || bad "generated indexes are not linguist-generated"
grep -q 'registers.sh generate' "$ROOT/bin/engine/release.sh" && ok "the release build generates the registers" || bad "release build does not generate the registers"

printf '\n%s\n' "----------------------------------------"
if [ "$fail" = 0 ]; then printf 'test_generated_unversioned.sh: all passed\n'; else printf 'test_generated_unversioned.sh: FAILED\n' >&2; fi
exit "$fail"
