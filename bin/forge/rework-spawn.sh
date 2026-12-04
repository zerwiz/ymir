#!/usr/bin/env bash
# rework-spawn.sh — the FIX step: a judge's NEEDS-REWORK is answered by a worker, not by a person waiting.
#
# WHY (2026-12-04, the Allfather's word: *"REVIEW; FIX; AND FUCKIGN MERGE"*). The house could already review
# (the judge) and merge (judge-merge, with merge.t1 auto), but between them sat a hole: a NEEDS-REWORK woke a
# seat and waited for a human-grade agent to pick it up. With no arm holder awake — or with one backing up from
# another machine — a green-by-content pull request sat forever. This closes the hole on the machine that holds
# the merge door, using only local workers.
#
#   rework-spawn.sh <pr> [--repo owner/name] [--max N] [--dry-run] [--force]
#
# What it does, once per (PR, judged head):
#   1. reads the judge's verdict items for that head from the report shelf;
#   2. refuses if this head has already been reworked MAX times (default 3) — a loop that cannot converge is a
#      fault to report, not a wheel to spin;
#   3. writes one brief that names the branch, the head and every item, verbatim;
#   4. seats a worker on that branch through the ONE spawn road (einherjar-spawn.sh), local-only so it pushes to
#      the branch that already has the pull request instead of opening a second one;
#   5. records the attempt, so review-watch's next pass judges the new head and judge-merge merges it.
#
# Exit: 0 seated or nothing to do · 1 a fault · 2 usage.
set -uo pipefail
VERSION="1.0.0"
if [ "${1-}" = "--help" ] || [ "${1-}" = "-h" ]; then
  sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 0
fi
[ "${1-}" = "--version" ] && { printf '%s\n' "$VERSION"; exit 0; }
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
ymir_home_root HOME_R 2>/dev/null || true
STATE="${YMIR_STATE_DIR:-${HOME_R:-$HOME/Documents/ymirhome}/state}"
REPORTS="$STATE/eindri-reports"
SPAWN="$ROOT/bin/agents/einherjar-spawn.sh"
PROJECT="${YMIR_REWORK_PROJECT:-$ROOT}"

PR=""; REPO="${YMIR_REPO_SLUG:-}"; MAX=3; DRY=0; FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2-}"; shift 2 ;;
    --max) MAX="${2-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --force) FORCE=1; shift ;;
    -*) printf 'rework-spawn: unknown option %s\n' "$1" >&2; exit 2 ;;
    *) PR="$1"; shift ;;
  esac
done
[ -n "$PR" ] || { printf 'rework-spawn: which pull request? rework-spawn.sh <pr> [--repo owner/name]\n' >&2; exit 2; }
command -v gh >/dev/null 2>&1 || { printf 'rework-spawn: no gh — nothing can be read\n' >&2; exit 1; }
[ -n "$REPO" ] && REPO_ARG=(--repo "$REPO") || REPO_ARG=()

meta="$(gh pr view "$PR" "${REPO_ARG[@]}" --json headRefOid,headRefName,title,url,isDraft,state 2>/dev/null)" || {
  printf 'rework-spawn: cannot read pull request %s\n' "$PR" >&2; exit 1; }
printf '%s' "$meta" >"$STATE/.rework-meta.json" 2>/dev/null || printf '%s' "$meta" >/tmp/.rework-meta.json
mtmp="$STATE/.rework-meta.json"; [ -s "$mtmp" ] || mtmp=/tmp/.rework-meta.json
HEAD="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("headRefOid",""))' "$mtmp")"
BRANCH="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("headRefName",""))' "$mtmp")"
TITLE="$(python3 -c 'import json,sys;print((json.load(open(sys.argv[1])).get("title") or "-").replace(chr(10)," "))' "$mtmp")"
URL="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("url",""))' "$mtmp")"
DRAFT="$(python3 -c 'import json,sys;print(str(json.load(open(sys.argv[1])).get("isDraft",False)).lower())' "$mtmp")"
PSTATE="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("state",""))' "$mtmp")"
rm -f "$mtmp"
[ -n "$HEAD" ] || { printf 'rework-spawn: %s has no head\n' "$PR" >&2; exit 1; }
[ "$PSTATE" = "OPEN" ] || { printf 'rework-spawn: %s is %s — nothing to rework\n' "$PR" "$PSTATE"; exit 0; }
[ "$DRAFT" = "true" ] && { printf 'rework-spawn: %s is a draft — a draft is not judged\n' "$PR"; exit 0; }

# the verdict for THIS head, from the shelf (the spine's own report path)
rid=""
if [ -n "$REPO" ]; then
  rid="pr-$(printf '%s' "$REPO" | sed 's|/|--|g; s|\.|-|g')-$PR-review"
fi
REPORT=""
for cand in "$REPORTS/$rid.md" "$REPORTS"/pr-*--"$PR"-review.md; do
  [ -f "$cand" ] || continue
  grep -q "judged-head: *$HEAD" "$cand" 2>/dev/null && { REPORT="$cand"; break; }
done
[ -n "$REPORT" ] || { printf 'rework-spawn: no verdict on the shelf for %s at %s — nothing to rework\n' "$PR" "${HEAD:0:12}"; exit 0; }
grep -qi "NEEDS-REWORK" "$REPORT" || { printf 'rework-spawn: the verdict on %s is not NEEDS-REWORK — nothing to do\n' "$PR"; exit 0; }

items="$(awk '/^## Findings/{f=1;next} /^## /{f=0} f' "$REPORT" 2>/dev/null | sed '/^[[:space:]]*$/d' | head -60)"
[ -n "$items" ] || items="$(grep -i -A12 'NEEDS-REWORK' "$REPORT" | sed '/^[[:space:]]*$/d' | head -40)"

# bounded: how many times has THIS head been sent to a worker?
tried_dir="$STATE/.rework"; mkdir -p "$tried_dir" 2>/dev/null || true
tried="$tried_dir/pr-$PR.$HEAD"
count=0; [ -f "$tried" ] && count="$(wc -l <"$tried" | tr -d ' ')"
if [ "$count" -ge "$MAX" ] && [ "$FORCE" -ne 1 ]; then
  printf 'rework-spawn: %s at %s has been reworked %s time(s) — stopping rather than spinning; a person should read it\n' "$PR" "${HEAD:0:12}" "$count" >&2
  exit 1
fi

brief="$HOME_R/hodd/data/rework-$PR/brief.md"
mkdir -p "$(dirname "$brief")"
cat >"$brief" <<EOF
# Rework pull request $PR — $TITLE

**Branch:** \`$BRANCH\` · **head judged:** \`$HEAD\` · **pull request:** $URL
**This is attempt $((count + 1)) of $MAX.**

A judge read this pull request and asked for rework. Its items, verbatim:

$items

## What to do

1. Work in this repository on the pull request's branch — \`git fetch origin && git checkout $BRANCH\` — not on a new
   branch, and do not open a second pull request.
2. Answer every item above, one at a time. If an item is a document, a body or a label rather than code, fix that in
   place; a record-only item needs no new commit.
3. Run the tests the change names, plus the gate rows it touches, before you push.
4. Commit under the account's no-reply identity, never force-push, and push to \`$BRANCH\`.
5. Write one line to the arm: what you changed, per item, and what you could not do.

**Never:** force-push · push to main · delete a record · invent a fix you did not prove. If an item cannot be
answered without a decision, say so in your line and stop — that is a finding, not a failure.
EOF

if [ "$DRY" -eq 1 ]; then
  printf 'rework-spawn[1]{pr,head,attempts,report,brief,would_seat}\n'
  printf '  "%s","%s","%s/%s","%s","%s","%s"\n' "$PR" "${HEAD:0:12}" "$((count + 1))" "$MAX" "$REPORT" "$brief" \
    "$SPAWN rework-$PR $PROJECT --mode local-only --harness pi --effort high"
  exit 0
fi

[ -x "$SPAWN" ] || { printf 'rework-spawn: no spawn road at %s\n' "$SPAWN" >&2; exit 1; }
out="$(cd "$PROJECT" && "$SPAWN" "rework-$PR" "$PROJECT" --mode local-only --harness pi --effort high 2>&1)"; rc=$?
printf '%s\n' "$out" | tail -4
if [ "$rc" -eq 0 ]; then
  printf '%s %s\n' "$(date -u +%FT%TZ)" "$HEAD" >>"$tried"
  printf 'rework-spawn: seated a worker for %s at %s (attempt %s of %s)\n' "$PR" "${HEAD:0:12}" "$((count + 1))" "$MAX"
else
  printf 'rework-spawn: the spawn failed (exit %s); the item stays for a person\n' "$rc" >&2
fi
exit "$rc"
