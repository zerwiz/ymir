#!/usr/bin/env bash
# --help is answered before anything runs (bin/gates/help-line.py)
# card:
#   id: pr-open
#   does: open a pull request with the house signature, refuse private shapes, and read the body back
#   when: open a pull request; create a PR; gh pr create
#   run: bin/forge/pr-open.sh --role <r> --house <h> --fleet <f> --errand <id> --authority <a> --proves <p> --title <t> --body-file <f>
#   effect: write, network
#   test: bin/forge/tests/test_pr_read_back.sh
# end card
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'pr-open.sh — source "$(dirname "$0")/pr-patterns.sh ROOT="$(cd "$(dirname "$0")/../.." && pwd) cd "$ROOT role=""; house=""; fleet=""; errand=""; authority="";…'; exit 0 ;; esac; fi
set -uo pipefail
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
source "$(dirname "$0")/pr-patterns.sh"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# PR_OPEN_DIR: the checkout to open the PR from, when a caller borrows this door for a repository that ships none
# (bin/forge/gather.sh). `gh pr create` reads the repository and the branch from the directory it runs in.
cd "${PR_OPEN_DIR:-$ROOT}" || { echo "error: no such checkout: ${PR_OPEN_DIR:-$ROOT}" >&2; exit 1; }
role=""; house=""; fleet=""; errand=""; authority=""; proves=""; title=""; bodyfile=""; dry=0
while [ $# -gt 0 ]; do
  case "$1" in
    --role) role="$2"; shift 2;;
    --house) house="$2"; shift 2;;
    --fleet) fleet="$2"; shift 2;;
    --errand) errand="$2"; shift 2;;
    --authority) authority="$2"; shift 2;;
    --proves) proves="$2"; shift 2;;
    --title) title="$2"; shift 2;;
    --body-file) bodyfile="$2"; shift 2;;
    --dry-run) dry=1; shift;;
    *) echo "unknown flag $1" >&2; exit 2;;
  esac
done
body="${bodyfile:+$(cat "$bodyfile")}"
sig="house: $house
fleet: $fleet
agent: $role (role: ship, errand: $errand)
authority: $authority
proves: $proves
never: a hostname, a tailnet or LAN address, a pane id, a home path, a mailbox, a token"
full="$sig"
[ -n "$body" ] && full="$sig

$body"
# A body that opens with a MERGE WITH A MERGE COMMIT banner (a gathered batch) keeps it as the
# PR's first line, above the signature, so the button's reader sees it before anything else.
case "$body" in
  "MERGE WITH A MERGE COMMIT"*|"Merge with a merge commit"*)
    banner=${body%%$'\n'*}; rest=${body#"$banner"}
    full="$banner

$sig$rest" ;;
esac
# check forbidden patterns
tmp=$(mktemp); printf '%s\n' "$full" > "$tmp"
if m=$(pr_pattern_match "$tmp"); then
  rm -f "$tmp"; echo "refused: $m" >&2; exit 3
fi
# the title is judged by the same matcher (RULES/53) — a body is not the only place a name can land
printf '%s\n' "$title" > "$tmp"
if m=$(pr_maker_match "$tmp"); then
  rm -f "$tmp"; echo "refused: PR title: $m" >&2; exit 3
fi
rm -f "$tmp"
if [ "$dry" = 1 ]; then
  printf '%s\n' "$full"; echo "DRY RUN OK"; exit 0
fi
pbody=$(mktemp)
printf '%s\n' "$full" > "$pbody"
url=$(gh pr create --title "$title" --body-file "$pbody"); grc=$?
url=$(printf '%s\n' "$url" | grep -Eo 'https?://[^[:space:]]+/pulls?/[0-9]+' | tail -1)
# An empty URL is a failure, never a PR: gh refused, the shim refused, or nothing printed.
if [ "$grc" -ne 0 ] || [ -z "$url" ]; then
  rm -f "$pbody"
  echo "error: no pull request was opened (gh pr create exit $grc, no PR URL printed)" >&2; exit 1
fi
# READ IT BACK (plan 387, phase 4): a human-facing write is done when GitHub holds what was sent. The body is fetched
# and compared, whitespace-trimmed; a mismatch or an empty body is said loudly and exits 4 — the PR stands, the URL
# is still printed, and the caller knows the body did not land as written.
# The body is read by `gh pr view`, and by the REST API when that fails (it has failed on the retired Projects
# (classic) field — plan 410); a body that did not land is written ONCE more through the REST API
# (bin/forge/pr-body.sh, which reads its own write back) before the mismatch is called.
sent="$(sed -e 's/[[:space:]]*$//' "$pbody" | sed -e '/./,$!d')"
read_body() {
  local b
  b="$(gh pr view "$url" --json body -q .body 2>/dev/null)" || b="$(bash "$ROOT/bin/forge/pr-body.sh" get "$url" 2>/dev/null)" || b=""
  printf '%s' "$b" | sed -e 's/\r$//' -e 's/[[:space:]]*$//' | sed -e '/./,$!d'
}
same() { [ "$(printf '%s' "$1" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')" = "$(printf '%s' "$sent" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')" ]; }
got="$(read_body)"
echo "$url"
if [ -n "$got" ] && same "$got"; then
  rm -f "$pbody"
  echo "read-back: the body on GitHub matches what was sent" >&2; exit 0
fi
if PR_BODY_GH=gh bash "$ROOT/bin/forge/pr-body.sh" set "$url" --body-file "$pbody" >/dev/null 2>&1; then
  rm -f "$pbody"
  echo "read-back: the body did not land as sent; it was written again through the REST API and now matches" >&2; exit 0
fi
rm -f "$pbody"
if [ -z "$got" ]; then
  echo "error: read-back: $url has an EMPTY body on GitHub — the body did not land, and the REST rewrite failed too" >&2; exit 4
fi
echo "error: read-back: the body on GitHub differs from the body sent for $url, and the REST rewrite failed too" >&2; exit 4
