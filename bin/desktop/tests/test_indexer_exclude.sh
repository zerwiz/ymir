#!/usr/bin/env bash
# test_indexer_exclude.sh — the indexer step adds, never removes, writes only on --apply, notes the changelog it
# is given (2026-12-03). Fenced: a fake gsettings keeping its values in a temp dir; the real desktop is not read.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
S="$ROOT/bin/desktop/indexer-exclude.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/indexer-exclude.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
mkdir -p "$TMP/kv"
printf "['po', 'CVS']\n" >"$TMP/kv/ignored-directories"
printf "['.trackerignore', '.git']\n" >"$TMP/kv/ignored-directories-with-content"
cat >"$TMP/gsettings" <<EOF
#!/bin/sh
case "\$1" in
  list-keys) exit 0 ;;
  get) cat "$TMP/kv/\$3" ;;
  set) printf '%s\n' "\$4" >"$TMP/kv/\$3" ;;
esac
EOF
chmod +x "$TMP/gsettings"
run() { GSETTINGS="$TMP/gsettings" TMPDIR="$TMP" bash "$S" "$@"; }

before="$(cat "$TMP/kv/ignored-directories")"
run >/dev/null
[ "$(cat "$TMP/kv/ignored-directories")" = "$before" ] && ok "the default shows and writes nothing" || bad "the default wrote"
run --check >/dev/null; [ $? = 1 ] && ok "--check finds the gap" || bad "--check passed a gap"
run --apply --changelog "$TMP/CHANGELOG.md" >/dev/null
d="$(cat "$TMP/kv/ignored-directories")"; c="$(cat "$TMP/kv/ignored-directories-with-content")"
case "$d" in *"'po'"*"'CVS'"*"'target'"*"'node_modules'"*"'*-wt'"*) ok "the dir list kept its entries and gained ours" ;; *) bad "dirs: $d" ;; esac
case "$c" in *"'.git'"*"'CACHEDIR.TAG'"*) ok "the content list kept .git and gained CACHEDIR.TAG" ;; *) bad "content: $c" ;; esac
grep -q 'desktop indexer kept out of build output' "$TMP/CHANGELOG.md" && grep -q 'undo: gsettings reset' "$TMP/CHANGELOG.md" \
  && ok "the named changelog got a dated line with the undo" || bad "no changelog line"
run --check >/dev/null && ok "--check passes once applied" || bad "--check still failed"
n="$(grep -c '^## ' "$TMP/CHANGELOG.md")"; run --apply --changelog "$TMP/CHANGELOG.md" >/dev/null
[ "$(grep -c '^## ' "$TMP/CHANGELOG.md")" = "$n" ] && ok "a second --apply changes nothing and notes nothing" || bad "a second apply wrote again"
GSETTINGS="$TMP/none" bash "$S" | grep -q '^SKIP' && ok "no indexer schema: SKIP, exit 0" || bad "no SKIP without the schema"
exit "$fail"
