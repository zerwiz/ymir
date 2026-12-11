#!/usr/bin/env bash
# test_pr_read_back.sh — a PR body is read back after it is written (plan 387, phase 4).
#   the body GitHub holds matches  → exit 0, the URL printed, "matches" said
#   the body differs or is empty   → exit 4, the URL still printed, the mismatch said loudly
# Hermetic: a fake gh on PATH. Usage: test_pr_read_back.sh · Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
mkdir -p "$T/bin"
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  "pr create")
    while [ $# -gt 0 ]; do [ "$1" = --body-file ] && cp "$2" "$SENT"; shift; done
    echo "https://github.com/acme/widget/pull/9" ;;
  "pr view")
    case "$MODE" in
      same) cat "$SENT" ;;
      diff) echo "something else entirely" ;;
      empty) printf '' ;;
      repair) echo "GraphQL: Projects (classic) is being deprecated" >&2; exit 1 ;;
    esac ;;
  "api "*)
    [ "$MODE" = repair ] || exit 1
    case "$*" in
      *"-X PATCH"*) f="${@: -1}"; cp "${f#body=@}" "$T_FIXED" ;;
      *) cat "$T_FIXED" 2>/dev/null || echo "not yet" ;;
    esac ;;
  *) exit 1 ;;
esac
GH
chmod +x "$T/bin/gh"
printf 'The hinge is mended.\n' >"$T/body.md"
args=(--role helm --house H --fleet F --errand e1 --authority A --proves P --title "widget: mend the hinge" --body-file "$T/body.md")
echo "test_pr_read_back"
for mode in same diff empty repair; do
  out="$(cd "$ROOT" && PATH="$T/bin:$PATH" SENT="$T/sent" T_FIXED="$T/fixed" MODE="$mode" bash bin/forge/pr-open.sh "${args[@]}" 2>&1)"; rc=$?
  case "$mode" in
    same) { [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'pull/9' && printf '%s' "$out" | grep -q 'matches'; } \
            && ok "a body that landed as written passes the read-back" || bad "same body" "rc=$rc $out" ;;
    diff) { [ "$rc" = 4 ] && printf '%s' "$out" | grep -q 'pull/9' && printf '%s' "$out" | grep -q 'differs'; } \
            && ok "a body that differs on GitHub exits 4 and still names the PR" || bad "different body" "rc=$rc $out" ;;
    empty) { [ "$rc" = 4 ] && printf '%s' "$out" | grep -q 'EMPTY'; } \
            && ok "an empty body on GitHub exits 4" || bad "empty body" "rc=$rc $out" ;;
    repair) { [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'REST API' && cmp -s "$T/fixed" "$T/sent"; } \
            && ok "a read gh pr view cannot make (Projects classic) is rewritten and read back through REST" || bad "REST repair" "rc=$rc $out" ;;
  esac
done
printf 'test_pr_read_back: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
