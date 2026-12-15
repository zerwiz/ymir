#!/usr/bin/env bash
# review-verdict.sh — the judge's ONE act of writing: its verdict, and nothing else.
#
# WHY: the judge is `edit: deny, write: deny` by charter, and that must stay — a reviewer that can
# edit the work it judges is not a reviewer. But a verdict has to be written somewhere, and a
# verdict spoken into a chat is not a record. So the judge writes through this door: one file, one
# shape, the sha it judged, and the ruleset it judged against.
#
# The verdict is what `bin/forge/ship.sh` reads. A verdict whose first line is REFUSE (or
# NEEDS-REWORK) is a refusal with no override; a verdict naming a sha the PR has left is stale and
# the merge door refuses it.
#
# Usage:
#   review-verdict.sh write <pr> --head <sha> --verdict PASS|REFUSE|NEEDS-REWORK \
#       [--repo owner/repo] [--ruleset <id>] --reason "<one line>" [--finding <text> …] [--json]
#   review-verdict.sh show <pr> [--repo owner/repo]
#   review-verdict.sh list
#
# Two file names are read, because two writers use them: the review spine (eindri-review-spawn.sh) writes
# pr-<owner>--<repo>-<n>-review.md (lower-cased), and this door's `write` and the review seat write pr-<n>-review.md.
# `show` with --repo reads the spine's name first, then the bare number; without --repo it reads the bare number,
# then the one spine file for that number, and refuses (naming them) when several repositories have one.
#
# Exit: 0 written · 1 a fault · 2 usage · 3 refused.
set -u
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
VERSION="1.0.0"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$ROOT/bin/vault/hoard-lib.sh" "$SCRIPT_DIR/../vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
STATE=""; hoard_state_dir STATE 2>/dev/null || true
[ -n "$STATE" ] || { printf 'review-verdict: the state dir is unresolved\n' >&2; exit 1; }
REPORTS="$STATE/eindri-reports"

die()    { printf 'review-verdict: %s\n' "$*" >&2; exit 1; }
usage()  { printf 'review-verdict: %s\n' "$*" >&2; exit 2; }
refuse() { printf 'review-verdict: REFUSED — %s\n' "$*" >&2; exit 3; }

ACTION="${1:-}"; shift || true
case "$ACTION" in write|show|list) ;; *) usage "action required: write | show | list" ;; esac

if [ "$ACTION" = "list" ]; then
  mkdir -p "$REPORTS"
  n=0
  printf 'verdicts[4]{pr,repo,head,verdict}:\n'
  for f in "$REPORTS"/pr-*-review.md; do
    [ -r "$f" ] || continue
    b="$(basename "$f")"
    pr="$(printf '%s' "$b" | sed -n 's/^pr-\([0-9]*\)-review\.md$/\1/p')"; repo=""
    if [ -z "$pr" ]; then   # the spine's name: pr-<owner>--<repo>-<n>-review.md
      pr="$(printf '%s' "$b" | sed -n 's/^pr-[a-z0-9._-]*--[a-z0-9._-]*-\([0-9][0-9]*\)-review\.md$/\1/p')"
      repo="$(printf '%s' "$b" | sed -n 's/^pr-\([a-z0-9._-]*\)--\([a-z0-9._-]*\)-[0-9][0-9]*-review\.md$/\1\/\2/p')"
    fi
    [ -n "$pr" ] || continue
    head="$(grep -oE '\b[0-9a-f]{40}\b' "$f" | head -1)"
    v="$(head -1 "$f")"
    printf '  "%s","%s","%s","%s"\n' "$pr" "$repo" "${head:0:12}" "$(printf '%s' "$v" | cut -c1-60)"
    n=$((n + 1))
  done
  [ "$n" -gt 0 ] || printf '  "none","","","no verdict has been written"\n'
  exit 0
fi

PR="${1:-}"; shift || true
[ -n "$PR" ] || usage "a PR number is required"
case "$PR" in ''|*[!0-9]*) usage "the PR must be a number" ;; esac
FILE="$REPORTS/pr-$PR-review.md"

if [ "$ACTION" = "show" ]; then
  SHOW_REPO=""
  while [ $# -gt 0 ]; do case "$1" in
    --repo) SHOW_REPO="${2:-}"; shift 2 ;;
    --repo=*) SHOW_REPO="${1#--repo=}"; shift ;;
    --json) shift ;;   # accepted as before; the verdict file is printed as it is
    *) usage "unknown argument $1" ;;
  esac; done
  if [ -n "$SHOW_REPO" ]; then
    case "$SHOW_REPO" in */*) ;; *) usage "--repo is owner/repo" ;; esac
    lc="$(printf '%s' "$SHOW_REPO" | tr '[:upper:]' '[:lower:]')"
    named="$REPORTS/pr-${lc%%/*}--${lc#*/}-$PR-review.md"
    if [ -r "$named" ]; then cat "$named"; exit 0; fi
    [ -r "$FILE" ] || refuse "no verdict for $SHOW_REPO#$PR at $named or $FILE"
    cat "$FILE"; exit 0
  fi
  if [ -r "$FILE" ]; then cat "$FILE"; exit 0; fi
  found=()
  for f in "$REPORTS"/pr-*--*-"$PR"-review.md; do
    [ -r "$f" ] || continue
    found+=("$f")
  done
  case "${#found[@]}" in
    0) refuse "no verdict for PR #$PR at $FILE or pr-<owner>--<repo>-$PR-review.md" ;;
    1) cat "${found[0]}"; exit 0 ;;
    *) refuse "PR #$PR has a verdict in ${#found[@]} repositories — name one with --repo: $(for f in "${found[@]}"; do basename "$f"; done | tr '\n' ' ')" ;;
  esac
fi

HEAD=""; VERDICT=""; REASON=""; REPO="${YMIR_SHIP_REPO:-zerwiz/ymir}"; RULESET=""; JSON=0
FINDINGS=()
while [ $# -gt 0 ]; do case "$1" in
  --head) HEAD="${2:-}"; shift 2 ;;
  --head=*) HEAD="${1#--head=}"; shift ;;
  --verdict) VERDICT="${2:-}"; shift 2 ;;
  --verdict=*) VERDICT="${1#--verdict=}"; shift ;;
  --reason) REASON="${2:-}"; shift 2 ;;
  --reason=*) REASON="${1#--reason=}"; shift ;;
  --repo) REPO="${2:-}"; shift 2 ;;
  --ruleset) RULESET="${2:-}"; shift 2 ;;
  --finding) FINDINGS+=("${2:-}"); shift 2 ;;
  --json) JSON=1; shift ;;
  *) usage "unknown argument $1" ;;
esac; done

case "$VERDICT" in
  PASS|REFUSE|NEEDS-REWORK) ;;
  "") usage "--verdict is required: PASS | REFUSE | NEEDS-REWORK" ;;
  *) usage "unknown verdict '$VERDICT' — PASS | REFUSE | NEEDS-REWORK" ;;
esac
case "$HEAD" in
  ""|*[!0-9a-f]*) usage "--head must be the full 40-character head sha the verdict judged" ;;
esac
[ "${#HEAD}" = 40 ] || usage "--head must be the FULL sha (40 hex), not an abbreviation — a verdict that cannot name the sha cannot be checked"
[ -n "$REASON" ] || usage "--reason is required: one line, and a refusal names the rule it applies"

# The head must still be the PR's head, or the verdict judges code nobody will merge.
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  now="$(gh pr view "$PR" -R "$REPO" --json headRefOid --jq '.headRefOid' 2>/dev/null || true)"
  if [ -n "$now" ] && [ "$now" != "$HEAD" ]; then
    refuse "PR #$PR is at ${now:0:12} but the verdict names ${HEAD:0:12} — judge the head that will be merged"
  fi
fi

mkdir -p "$REPORTS" || die "cannot create $REPORTS"
TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
[ -n "$RULESET" ] || RULESET="$(bash "$ROOT/bin/forge/review-rules.sh" "$ROOT" 2>/dev/null | sed -n 's/.*ruleset[^0-9a-f]*\([0-9a-f]\{8,\}\).*/\1/p' | head -1)"

{
  printf '%s — PR #%s\n\n' "$VERDICT" "$PR"
  printf 'pr: %s\nrepo: %s\nhead: %s\nruleset: %s\njudged_by: %s\njudged_at: %s\n\n' \
    "$PR" "$REPO" "$HEAD" "${RULESET:-unrecorded}" "$(hostname -s 2>/dev/null || echo seat)" "$TS"
  printf '## The verdict\n\n%s\n\n' "$REASON"
  if [ "${#FINDINGS[@]}" -gt 0 ]; then
    printf '## Findings\n\n'
    for f in "${FINDINGS[@]}"; do printf -- '- %s\n' "$f"; done
    printf '\n'
  fi
  printf '## CHANGE LOG\n\n- **%s** — written by review-verdict.sh (plan 206); this file is append-only by\n  correction, never by rewrite.\n' "$TS"
} >"$FILE.tmp" && mv "$FILE.tmp" "$FILE" || die "the verdict could not be written at $FILE"

# ── DELIVERY AND THE CALL FOR A HAND (plan 206 §12, the Allfather's word 2026-11-07) ─────────────
# "the review agent aren't telling any agent or the user" · "he needs to call for an agent to resolve
# the problems". Both are this block: a verdict is DELIVERED through the one hotline (so Runes is
# always written and the arm carries it), and a refusal SEATS A SMITH by the repair errand, because a
# REFUSE that only writes a file leaves the branch untouched and the next tick refuses it again.
if [ -x "$ROOT/bin/notify/send.sh" ]; then
  case "$VERDICT" in
    REFUSE|NEEDS-REWORK) SEV=HIGH ;;
    *)                   SEV=INFO ;;
  esac
  if bash "$ROOT/bin/notify/send.sh" --source review --severity "$SEV" \
       --key "review:pr-$PR.$HEAD" \
       --message "review verdict on PR #$PR: $VERDICT — $REASON (head ${HEAD:0:12}, ruleset ${RULESET:-unrecorded}, judged on $(hostname -s 2>/dev/null || echo seat))" \
       >/dev/null 2>&1; then
    printf 'review-verdict: delivered — the rune is written and the arm carries it\n' >&2
  else
    printf 'review-verdict: the verdict is written but the NOTIFY FAILED — the hotline is down; the file is the only record\n' >&2
  fi
fi

# A refusal summons a hand, automatically. One marker per head, so a branch that keeps failing
# cannot become a spawn storm; the gating is the machine's role, as everywhere else on the heart.
if [ "$VERDICT" != "PASS" ] && [ "${YMIR_REVIEW_SELF:-auto}" != 0 ]; then
  rmarker="$STATE/.reviewed/repaired-pr-$PR.$HEAD"
  if [ ! -f "$rmarker" ] && [ -x "$ROOT/bin/seat/herdr-run.sh" ] && [ -r "$ROOT/bin/forge/repair-errand.md" ]; then
    # @REPO@ and @REVIEW@ are the checkout this door runs in and the verdict file it just wrote:
    # the brief names the machine's paths at dispatch time, never in the public tree (RULES/04).
    brief="$(sed -e "s|@PR@|$PR|g" -e "s|@HEAD@|$HEAD|g" -e "s|@VERDICT@|$VERDICT|g" \
      -e "s|@REPO@|$ROOT|g" -e "s|@REVIEW@|$FILE|g" \
      "$ROOT/bin/forge/repair-errand.md" 2>/dev/null || true)"
    brief_file="$STATE/.reviewed/errand-repair-$PR.md"
    mkdir -p "$STATE/.reviewed" 2>/dev/null || true
    printf '%s\n' "$brief" >"$brief_file" 2>/dev/null || true
    # A SMITH WORKS IN A WORKTREE — never the main tree (an agent's checkout must not be what a
    # hand edits), and never the judge's clone (that one judges the delivered commit).
    wt="$ROOT/.yggdrasil/repair-smith-$PR"
    git -C "$ROOT" worktree add -f -q "$wt" "$HEAD" >/dev/null 2>&1 || true
    if [ -n "$brief" ] && [ -d "$wt" ] && [ -x "$ROOT/bin/forge/smith-seat.sh" ] \
       && bash "$ROOT/bin/forge/smith-seat.sh" ensure --role sindri --brief "$brief_file" \
            --cwd "$wt" --label "repair-smith-$PR" \
            --prompt "Your brief is attached as the second system prompt. Do the errand now: fix exactly what the verdict names, run the wards, push the branch, and report." >/dev/null 2>&1; then
      mkdir -p "$STATE/.reviewed" 2>/dev/null || true
      : >"$rmarker" 2>/dev/null || true
      printf 'review-verdict: a smith was called for PR #%s — the repair errand is seated (plan 206 §12)\n' "$PR" >&2
    else
      printf 'review-verdict: the smith could NOT be seated for PR #%s — no herdr shell pane; the refusal stands and waits for a hand\n' "$PR" >&2
    fi
  fi
fi

if [ "$JSON" = 1 ]; then
  printf '{"pr":%s,"head":"%s","verdict":"%s","file":"%s"}\n' "$PR" "$HEAD" "$VERDICT" "$FILE"
else
  printf 'verdict[4]{pr,head,verdict,file}:\n  "%s","%s","%s","%s"\n' "$PR" "${HEAD:0:12}" "$VERDICT" "$FILE"
fi
