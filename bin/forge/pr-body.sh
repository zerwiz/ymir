#!/usr/bin/env bash
# pr-body.sh — read and write a pull request's body through the REST API, and read a write back.
#
# WHY (plan 410, 2026-12-11). `gh pr edit` failed on the retired Projects (classic) field, so a body edit did
# nothing, quietly. A gathered batch's merge-commit marker lives in its body, so a body that did not land could let
# a batch be squashed. This door uses only `gh api repos/<owner>/<repo>/pulls/<n>`, which that field cannot break,
# and a write counts only when the read-back matches.
#
# Usage:
#   pr-body.sh get <n|url> [--repo owner/repo]                  print the body
#   pr-body.sh set <n|url> --body-file F [--repo owner/repo]    write it, then read it back
#
# A URL names its own repository; with a bare number, --repo or the checkout's own repository is used.
# Env: PR_BODY_GH (the gh door, default gh).
# Exit: 0 done · 1 GitHub refused or did not answer · 2 usage · 4 written, but the read-back differs.

# card:
#   id: pr-body
#   does: read or write a pull request body through the REST API and read the write back
#   when: edit a PR body; gh pr edit fails; Projects classic error; fix a PR description
#   run: bin/forge/pr-body.sh set <n|url> --body-file <file>
#   effect: read, write, network
#   test: bin/forge/tests/test_pr_body.sh
#   reason: gh pr edit fails on the retired Projects (classic) field; no house door wrote a body by REST
# end card
set -u
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
case "${1-}" in
  -h|--help|'') sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  -v|-V|--version) printf '1.0.0\n'; exit 0 ;;
esac
GH="${PR_BODY_GH:-gh}"
VERB="$1"; shift
REF="${1-}"; [ -n "$REF" ] && shift
REPO=""; FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2-}"; shift 2 ;;
    --body-file) FILE="${2-}"; shift 2 ;;
    *) printf 'error: unknown argument %s\nhelp: pr-body.sh get|set <n|url> [--repo owner/repo] [--body-file F]\n' "$1" >&2; exit 2 ;;
  esac
done
case "$REF" in
  http*://*/*/*/pull/[0-9]*|http*://*/*/*/pulls/[0-9]*)
    _host="${REF#*://}"; _host="${_host%%/*}"
    [ "$_host" = github.com ] || export GH_HOST="$_host"   # `gh api` has no --repo: the host is named here
    REPO="$(printf '%s' "$REF" | sed -nE 's#^https?://[^/]+/([^/]+/[^/]+)/pulls?/.*#\1#p')"
    REF="$(printf '%s' "$REF" | sed -nE 's#.*/pulls?/([0-9]+).*#\1#p')" ;;
  ''|*[!0-9]*) printf 'error: name the pull request: a number or its URL\nhelp: pr-body.sh get 12 --repo owner/repo\n' >&2; exit 2 ;;
esac
if [ -n "$REPO" ]; then API="repos/$REPO/pulls/$REF"; else API="repos/{owner}/{repo}/pulls/$REF"; fi

norm() { sed -e 's/\r$//' -e 's/[[:space:]]*$//' | sed -e '/./,$!d' | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'; }

get_body() { "$GH" api "$API" --jq '.body // ""' 2>/dev/null; }

case "$VERB" in
  get)
    out="$(get_body)" || { printf 'error: GitHub did not answer for %s\n' "$API" >&2; exit 1; }
    printf '%s\n' "$out" ;;
  set)
    [ -n "$FILE" ] && [ -r "$FILE" ] || { printf 'error: set needs --body-file <readable file>\n' >&2; exit 2; }
    "$GH" api -X PATCH "$API" -F "body=@$FILE" >/dev/null 2>&1 \
      || { printf 'error: GitHub refused the body for %s\n' "$API" >&2; exit 1; }
    got="$(get_body)" || { printf 'error: the body was sent, and the read-back did not answer (%s)\n' "$API" >&2; exit 4; }
    if [ "$(printf '%s\n' "$got" | norm)" != "$(norm <"$FILE")" ]; then
      printf 'error: read-back: the body on GitHub differs from the body sent (%s)\n' "$API" >&2; exit 4
    fi
    printf 'pr-body: the body of %s is written and read back\n' "$API" ;;
  *) printf 'error: unknown verb %s (get · set)\n' "$VERB" >&2; exit 2 ;;
esac
