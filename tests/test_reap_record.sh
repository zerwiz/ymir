#!/usr/bin/env bash
# test_reap_record.sh — no local-only branch is deleted before its record row is on disk (plan 403 §3.4).
#
#   test_reap_record.sh                 # both ways: the real door passes, a door that skips the record fails
#   test_reap_record.sh --judge <door>  # judge one door: exit 0 record-first, 1 a branch went unrecorded
#
# The judge is a git `reference-transaction` hook in a throwaway repository: at the moment git is about to
# delete a branch that has no copy on origin, it looks for that commit in the record. So a record written
# AFTER the deletion fails exactly like no record at all.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

judge() (  # <reap door>
  . "$ROOT/tests/reap_fixture.sh"
  trap 'rm -rf "$T"' EXIT
  make_repo
  rec="$T/record"
  for b in only-here ahead merged-local; do
    printf '%s %s\n' "refs/heads/$b" "$(git -C "$R" rev-parse "$b")"
  done >"$T/only-copies"
  cat >"$R/.git/hooks/reference-transaction" <<HOOK
#!/usr/bin/env bash
[ "\$1" = prepared ] || exit 0
while read -r old new ref; do
  case "\$new" in *[!0]*) continue ;; esac
  sha="\$(awk -v r="\$ref" '\$1 == r { print \$2 }' "$T/only-copies")"
  [ -n "\$sha" ] || continue
  printf '%s\n' "\$ref" >>"$T/seen"
  grep -qrF -- "\$sha" "$rec" 2>/dev/null || printf '%s\n' "\$ref" >>"$T/unrecorded"
done
exit 0
HOOK
  chmod +x "$R/.git/hooks/reference-transaction"
  "$1" "$R" --apply --record "$rec" >"$T/out" 2>&1
  seen="$(sort -u "$T/seen" 2>/dev/null | grep -c .)"
  if [ -s "$T/unrecorded" ]; then
    printf '  deleted with no record row first: %s\n' "$(sort -u "$T/unrecorded" | tr '\n' ' ')"; exit 1
  fi
  if [ "$seen" != 3 ]; then
    printf '  expected 3 local-only deletions, saw %s — the judge proved nothing\n' "$seen"; cat "$T/out"; exit 1
  fi
  exit 0
)

if [ "${1-}" = --judge ]; then judge "${2:?--judge needs a door}"; exit $?; fi

fails=0
if judge "$ROOT/bin/forge/reap.sh"; then printf '  ok    the door records every local-only branch before deleting it\n'
else printf '  FAIL  the door deleted a branch it had not recorded\n'; fails=1; fi

# the other way: the same door with its record step cut out must be caught
S="$(mktemp -d "${TMPDIR:-/tmp}/reap-sabotage.XXXXXX")"
trap 'rm -rf "$S"' EXIT
mkdir -p "$S/bin/forge"; cp -r "$ROOT/bin/vault" "$S/bin/vault"
cp "$ROOT/bin/forge/landed-lib.sh" "$S/bin/forge/landed-lib.sh"   # the door's shared landed test
sed 's/^  write_record || die /  true || die /' "$ROOT/bin/forge/reap.sh" >"$S/bin/forge/reap.sh"
chmod +x "$S/bin/forge/reap.sh"
if cmp -s "$ROOT/bin/forge/reap.sh" "$S/bin/forge/reap.sh"; then
  printf '  FAIL  the sabotage did not apply — the failing direction is unproven\n'; fails=1
elif judge "$S/bin/forge/reap.sh" >"$S/judge.out" 2>&1; then
  printf '  FAIL  a door with no record step passed the judge\n'; fails=1
elif ! grep -q 'deleted with no record row first' "$S/judge.out"; then
  printf '  FAIL  the sabotaged door failed for another reason:\n'; cat "$S/judge.out"; fails=1
else
  printf '  ok    a door that deletes without the record is refused\n'
fi

[ "$fails" = 0 ] && printf 'test_reap_record: all passed\n'
exit "$fails"
