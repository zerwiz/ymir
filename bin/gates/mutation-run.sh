#!/usr/bin/env bash
# mutation-run.sh — a test proves itself by failing: each fixed bug is put back, and its test must go red (plan 389, phase 4).
# card:
#   id: mutation-run
#   does: put each fixed bug back in a throwaway worktree and require its test to go red
#   when: does this test catch anything; test that cannot fail; mutation test; prove a test
#   run: bin/gates/mutation-run.sh --last 30
#   effect: read
# end card
#
#   mutation-run.sh [--last N] [--commit SHA ...] [--keep]
#
# For each of the last N commits (default 30) on the current branch that added a fix note under docs/fixes/ AND
# changed a test, a throwaway worktree is made at that commit, the commit's non-test code changes are reverted
# (the bug is put back), and the tests the commit touched are run there:
#   - red    the test catches the bug it was written for — good
#   - green  the test stays green with the bug back: it cannot fail, so it proves nothing ("cannot fail")
#   - skip   no runnable test (a test kind this door does not know), or the revert did not apply cleanly
# Nothing in the real tree changes; every worktree is removed unless --keep.
#
# Runnable tests: `*.sh` (bash), `test_*.py` (python3 -m unittest by path), `*.test.ts|*.test.mjs` (node --test).
# Exit: 0 no test that cannot fail · 1 at least one test cannot fail · 2 usage.
# The last line is a marker with counts: `mutation-run: red=<n> green=<n> skip=<n>`.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 2
LAST=30; KEEP=0; COMMITS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --last) LAST="${2:-}"; shift 2 ;;
    --commit) COMMITS+=("${2:-}"); shift 2 ;;
    --keep) KEEP=1; shift ;;
    -h|--help) sed -n '2,24p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit 0 ;;
    *) printf 'error: unknown option %s\n' "$1" >&2; exit 2 ;;
  esac
done
case "$LAST" in ''|*[!0-9]*) printf 'error: --last takes a number\n' >&2; exit 2 ;; esac

is_test() { case "$1" in */tests/*|*/test/*|tests/*|*test_*|*.test.*) return 0 ;; *) return 1 ;; esac; }
is_doc()  { case "$1" in docs/*|*.md|FEATURES.md) return 0 ;; *) return 1 ;; esac; }

if [ "${#COMMITS[@]}" -eq 0 ]; then
  while IFS= read -r sha; do
    files="$(git show --name-only --format= "$sha")"
    printf '%s\n' "$files" | grep -q '^docs/fixes/' || continue
    has_test=0; has_code=0
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      if is_test "$f"; then has_test=1; elif ! is_doc "$f"; then has_code=1; fi
    done <<< "$files"
    [ "$has_test" = 1 ] && [ "$has_code" = 1 ] && COMMITS+=("$sha")
    [ "${#COMMITS[@]}" -ge "$LAST" ] && break
  done < <(git rev-list --no-merges -n 400 HEAD)
fi

run_test() {  # <worktree> <path> -> 0 green, 1 red, 2 not runnable
  local wt="$1" t="$2"
  [ -f "$wt/$t" ] || return 2
  case "$t" in
    *.sh) (cd "$wt" && timeout 300 bash "$t" >/dev/null 2>&1) ;;
    *test_*.py) (cd "$wt" && timeout 300 python3 -m unittest "$(printf '%s' "${t%.py}" | tr / .)" >/dev/null 2>&1 \
                  || timeout 300 python3 "$t" >/dev/null 2>&1) ;;
    *.test.ts|*.test.mjs|*.test.js) (cd "$wt" && timeout 300 node --test "$t" >/dev/null 2>&1) ;;
    *) return 2 ;;
  esac
  [ $? = 0 ] && return 0 || return 1
}

red=0; green=0; skip=0; TMP="$(mktemp -d)"
trap '[ "$KEEP" = 1 ] || { for w in "$TMP"/wt-*; do [ -d "$w" ] && git worktree remove --force "$w" >/dev/null 2>&1; done; rm -rf "$TMP"; }' EXIT
printf 'mutation[%s]{commit,test,result}:\n' "${#COMMITS[@]}"
for sha in "${COMMITS[@]}"; do
  short="$(git rev-parse --short "$sha")"; wt="$TMP/wt-$short"
  git worktree add -q --detach "$wt" "$sha" >/dev/null 2>&1 || { printf '  "%s","-","skip: no worktree"\n' "$short"; skip=$((skip+1)); continue; }
  code=(); tests=()
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if is_test "$f"; then tests+=("$f"); elif ! is_doc "$f"; then code+=("$f"); fi
  done < <(git show --name-only --format= "$sha")
  # put the bug back: the code files return to the parent's version (a file the fix added is removed)
  if ! (cd "$wt" && for f in "${code[@]}"; do
          if git cat-file -e "$sha^:$f" 2>/dev/null; then git checkout -q "$sha^" -- "$f"; else rm -f "$f"; fi
        done); then
    printf '  "%s","-","skip: the revert did not apply"\n' "$short"; skip=$((skip+1)); continue
  fi
  for t in "${tests[@]}"; do
    run_test "$wt" "$t"; rc=$?
    case "$rc" in
      1) red=$((red+1)); printf '  "%s","%s","red"\n' "$short" "$t" ;;
      0) green=$((green+1)); printf '  "%s","%s","green — cannot fail"\n' "$short" "$t" ;;
      *) skip=$((skip+1)); printf '  "%s","%s","skip"\n' "$short" "$t" ;;
    esac
  done
done
printf 'mutation-run: red=%s green=%s skip=%s\n' "$red" "$green" "$skip"
[ "$green" = 0 ]
