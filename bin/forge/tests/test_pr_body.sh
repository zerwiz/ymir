#!/usr/bin/env bash
# test_pr_body.sh — a PR body is written and read by the REST API, never by `gh pr edit` (plan 410).
# Hermetic: a fake gh that keeps the body in a file and answers only `api`.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/forge/pr-body.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; n=0
ok() { n=$((n + 1)); printf '  ok   %s\n' "$1"; }
bad() { n=$((n + 1)); fail=1; printf '  FAIL %s\n' "$1"; }
cat >"$T/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG"
[ "$1" = api ] || { echo "only the REST road is allowed here: $*" >&2; exit 1; }
case "$*" in
  *"-X PATCH repos/acme/widget/pulls/9 -F body=@"*)
    [ "${REFUSE:-0}" = 1 ] && exit 1
    f="${@: -1}"; f="${f#body=@}"; if [ "${MANGLE:-0}" = 1 ]; then echo mangled >"$STORE"; else cp "$f" "$STORE"; fi ;;
  "api repos/acme/widget/pulls/9 --jq .body // \"\"") cat "$STORE" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$T/gh"
export PR_BODY_GH="$T/gh" LOG="$T/log" STORE="$T/store"
printf 'old body\n' >"$STORE"
printf 'MERGE WITH A MERGE COMMIT — a batch\n\nthe rest\n' >"$T/new.md"
echo test_pr_body
[ "$(bash "$DOOR" get https://github.com/acme/widget/pull/9)" = "old body" ] && ok "get reads the body by REST, from a URL" || bad "get"
bash "$DOOR" set 9 --repo acme/widget --body-file "$T/new.md" >/dev/null; rc=$?
[ "$rc" = 0 ] && cmp -s "$STORE" "$T/new.md" && ok "set writes the body and reads it back" || bad "set (rc $rc)"
MANGLE=1 bash "$DOOR" set https://github.com/acme/widget/pull/9 --body-file "$T/new.md" >/dev/null 2>&1; rc=$?
[ "$rc" = 4 ] && ok "a body that did not land as sent exits 4" || bad "mangled read-back (rc $rc)"
REFUSE=1 bash "$DOOR" set https://github.com/acme/widget/pull/9 --body-file "$T/new.md" >/dev/null 2>&1; rc=$?
[ "$rc" = 1 ] && ok "a refused write exits 1" || bad "refused (rc $rc)"
bash "$DOOR" set nine --body-file "$T/new.md" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "a PR that is no number or URL is a usage error" || bad "usage (rc $rc)"
grep -q 'pr edit' "$LOG" && bad "gh pr edit was called" || ok "gh pr edit is never called"
printf 'test_pr_body: %s checks, %s\n' "$n" "$([ "$fail" = 0 ] && echo 'all passed' || echo 'FAILURES above')"
exit "$fail"
