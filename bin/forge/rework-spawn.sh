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
#   1. reads the judge's verdict items for that head: YMIR_REWORK_ITEMS when judge-merge hands them, else the
#      report's TOON verdict tail (one item per line), else its '## Findings'; the shelf it read is named;
#   2. refuses once the pull request has been sent to a worker MAX times (default 3), counted across every
#      head — each worker's push makes a new head, so a count per head would never stop; a loop that cannot
#      converge is a fault to report, not a wheel to spin;
#   3. writes one brief that names the branch, the head and every item, verbatim;
#   3b. when a rework errand is ALREADY LIVE on the same pull request (whoever seated it), seats nobody: the items of
#      the new head go INTO that errand's inbox, once per head, and the door answers `held` (exit 3). It used to exit 0
#      here, so judge-merge settled the NEEDS-REWORK verdict and the new head's items reached no worker and nothing
#      warned (judge of #1037, 2026-12-10); exit 3 is not success, so the caller leaves the verdict unsettled;
#   4. seats a worker through the ONE spawn road (einherjar-spawn.sh), cut from the repository's own clone
#      (YMIR_REWORK_PROJECT, which judge-merge sets; never the pin's release folder, which is not a git tree),
#      local-only so it pushes to the branch that already has the pull request instead of opening a second one,
#      and with an EXPLICIT return address (--reply-to arm:<machine>, YMIR_REWORK_REPLY_TO overrides): this step
#      runs from a clock, where reply-to.sh finds no pane, no hermes session and no arm of its own and refuses
#      with exit 2, so the spawn died before a worker was seated (measured 2026-12-04);
#   5. records the attempt, so review-watch's next pass judges the new head and judge-merge merges it.
#
# Exit: 0 seated or nothing to do · 1 a fault or the bound reached · 2 usage · 3 held: a live rework errand holds the pull request, and this head's items are in its inbox · 4 waiting: every local rework slot is taken.
set -uo pipefail
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
VERSION="1.0.0"
if [ "${1-}" = "--help" ] || [ "${1-}" = "-h" ]; then
  sed -n '2,/^# Exit:/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 0
fi
[ "${1-}" = "--version" ] && { printf '%s\n' "$VERSION"; exit 0; }
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
_hs=""; _hd=""
hoard_state_dir _hs 2>/dev/null || _hs=""
hoard_data_dir _hd 2>/dev/null || _hd=""
# the same roots einherjar-spawn reads, so the brief written here is the brief the spawn finds
STATE="${BROKK_STATE_OVERRIDE:-${YMIR_STATE_DIR:-$_hs}}"
DATA="${BROKK_DATA_OVERRIDE:-$_hd}"
unset _hs _hd
REPORTS="$STATE/eindri-reports"
SPAWN="${YMIR_REWORK_SPAWN:-$ROOT/bin/agents/einherjar-spawn.sh}"
# The clone the worker is cut from. judge-merge always sets YMIR_REWORK_PROJECT (to clone_of <repo>); SET but EMPTY
# means the registry names no local clone of that repository, and is refused below — falling back to this tree
# would seat a worker in the door's own clone and send it to fetch and push another repository's branch here
# (judge of #998, 2026-12-05). Only a by-hand run that sets nothing falls back to this tree, and is checked the same.
if [ "${YMIR_REWORK_PROJECT+set}" = set ]; then PROJECT="$YMIR_REWORK_PROJECT"; else PROJECT="$ROOT"; fi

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
case "$MAX" in ''|*[!0-9]*) printf 'rework-spawn: --max wants a number, got %s\n' "$MAX" >&2; exit 2 ;; esac
[ -n "$PR" ] || { printf 'rework-spawn: which pull request? rework-spawn.sh <pr> [--repo owner/name]\n' >&2; exit 2; }
case "$PR" in *[!0-9]*) printf 'rework-spawn: a pull request is a number, got %s\n' "$PR" >&2; exit 2 ;; esac
[ -n "$STATE" ] && [ -n "$DATA" ] || { printf 'rework-spawn: the home cannot be resolved — no state or data folder\n' >&2; exit 1; }
command -v gh >/dev/null 2>&1 || { printf 'rework-spawn: no gh — nothing can be read\n' >&2; exit 1; }
[ -n "$REPO" ] && REPO_ARG=(--repo "$REPO") || REPO_ARG=()

meta="$(gh pr view "$PR" "${REPO_ARG[@]}" --json headRefOid,headRefName,title,url,isDraft,state 2>/dev/null)" || {
  printf 'rework-spawn: cannot read pull request %s\n' "$PR" >&2; exit 1; }
# one read, no shared scratch file: two passes at once must not read each other's pull request
{ IFS= read -r HEAD; IFS= read -r BRANCH; IFS= read -r TITLE; IFS= read -r URL; IFS= read -r DRAFT; IFS= read -r PSTATE; } < <(
  printf '%s' "$meta" | python3 -c '
import json, sys
d = json.load(sys.stdin)
for k in ("headRefOid", "headRefName", "title", "url"):
    print(str(d.get(k) or "").replace("\n", " "))
print(str(bool(d.get("isDraft"))).lower()); print(d.get("state") or "")' 2>/dev/null)
[ -n "$HEAD" ] && [ -n "$BRANCH" ] || { printf 'rework-spawn: %s has no head or branch\n' "$PR" >&2; exit 1; }
[ "$PSTATE" = "OPEN" ] || { printf 'rework-spawn: %s is %s — nothing to rework\n' "$PR" "$PSTATE"; exit 0; }
[ "$DRAFT" = "true" ] && { printf 'rework-spawn: %s is a draft — a draft is not judged\n' "$PR"; exit 0; }

# the verdict for THIS head, from the shelf (the spine's own report path)
rid=""
if [ -n "$REPO" ]; then
  rid="pr-$(printf '%s' "$REPO" | sed 's|/|--|g; s|\.|-|g')-$PR-review"
fi
REPORT=""
# a judge seated from an errand's own done files <errand>-review.md; the judged head names it as surely (P-0108)
for cand in "$REPORTS/$rid.md" "$REPORTS"/pr-*--"$PR"-review.md "$REPORTS"/*-review.md; do
  [ -f "$cand" ] || continue
  grep -q "judged-head: *$HEAD" "$cand" 2>/dev/null && { REPORT="$cand"; break; }
done
# the shelf read is named: a by-hand run from a seat resolves its own private shelf, and a bare
# 'nothing to rework' would hide that it looked in the wrong place
# Items handed in by the caller need no report here: a cross-repository judge files elsewhere (P-0044).
[ -n "$REPORT" ] || [ -n "${YMIR_REWORK_ITEMS:-}" ] || { printf 'rework-spawn: no verdict on the shelf %s for %s at %s — nothing to rework\n' "$REPORTS" "$PR" "${HEAD:0:12}"; exit 0; }
REC_REPO="$REPO"
[ -n "$REC_REPO" ] || REC_REPO="$(printf '%s' "$URL" | sed -nE 's#^https?://[^/]+/([^/]+/[^/]+)/pulls?/.*#\1#p')"
verdict_word="" items=""
if [ -n "$REPORT" ]; then
  # THE ONE VERDICT RECORD (plan 439): the record is validated and written by judge_place.py once; here we only
  # ask it for the record of this head. A report's prose never decides the verdict on its own.
  _rid="$(basename "$REPORT" .md)"
  _vjson=""
  if [ -n "$REC_REPO" ] && _vjson="$(python3 "$ROOT/bin/forge/judge_place.py" record --repo "$REC_REPO" --pr "$PR" --head "$HEAD" --review "$_rid" --report "$REPORT" 2>/dev/null)"; then
    verdict_word="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("verdict",""))' "$_vjson" 2>/dev/null || true)"
    items="$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1])).get("items") or []))' "$_vjson" 2>/dev/null || true)"
  else
    grep -qi "NEEDS-REWORK" "$REPORT" && verdict_word="NEEDS-REWORK"
  fi
fi
[ -n "$verdict_word" ] || verdict_word="${YMIR_REWORK_ITEMS:+NEEDS-REWORK}"
[ "$verdict_word" = "NEEDS-REWORK" ] || { printf 'rework-spawn: the verdict on %s in %s is not NEEDS-REWORK — nothing to do\n' "$PR" "$REPORT"; exit 0; }

# The items, one per line. The record's items win; a cross-repository hand-off uses YMIR_REWORK_ITEMS (P-0044).
items="${YMIR_REWORK_ITEMS:-$items}"
[ -n "$items" ] || items="$(awk '/^## Findings/{f=1;next} /^## /{f=0} f' "$REPORT" 2>/dev/null | sed '/^[[:space:]]*$/d' | head -60)"
[ -n "$items" ] || items="$(grep -i -A12 'NEEDS-REWORK' "$REPORT" | sed '/^[[:space:]]*$/d' | head -40)"

brk() { YMIR_BREAKER_DIR="${YMIR_BREAKER_DIR:-$STATE/breaker}" bash "$ROOT/bin/agents/breaker.sh" "$@"; }
goal="${REPO:+$REPO}#$PR"

# bounded per PULL REQUEST, across heads: a worker's push makes a new head, so a count per head never stops
tried_dir="$STATE/.rework"; mkdir -p "$tried_dir" 2>/dev/null || true
# ONE (PR, HEAD) SEAT LOCK (P-0192): the live-errand check, the attempt count and the seat are one critical
# section, so two callers at once cannot both pass the check and seat two workers in one worktree.
_slug="$(printf '%s' "$REPO" | tr '/.' '--')"
LOCK="$tried_dir/seat-$PR${_slug:+.${_slug}}-${HEAD:0:12}.lock"
if command -v flock >/dev/null 2>&1; then
  exec 9>"$LOCK"
  flock 9
else
  _waited=0
  while ! mkdir "$LOCK.d" 2>/dev/null; do
    _waited=$((_waited + 1))
    if [ "$_waited" -ge 300 ]; then
      printf 'rework-spawn: %s at %s is being seated by another caller — not seating a second worker\n' "$PR" "${HEAD:0:12}" >&2
      exit 4
    fi
    sleep 1
  done
  trap 'rmdir "$LOCK.d" 2>/dev/null || true' EXIT
fi
tried="$tried_dir/pr-$PR${REPO:+.$(printf '%s' "$REPO" | tr '/' '-')}"
count=0; [ -f "$tried" ] && count="$(grep -c . "$tried" 2>/dev/null)"; count="${count:-0}"
if [ "$count" -ge "$MAX" ] && [ "$FORCE" -ne 1 ]; then
  printf 'rework-spawn: %s has been sent to a worker %s time(s) — stopping rather than spinning; a person should read it\n' "$PR" "$count" >&2
  [ "$DRY" -eq 1 ] || [ -e "$tried.escalated" ] || { brk end rework "$goal" escalated --wake \
    --detail "sent to a worker $count time(s) and the judge still asks for rework" && : >"$tried.escalated"; }
  exit 1
fi
# ONE WORKER PER PULL REQUEST, whoever seated it (2026-12-10). The count above only knows this door's own seats;
# on 2026-12-10 the helm seated rework-1021 and rework-1025 by hand while this door seated rework-1021-2f9ce6e and
# rework-1025-aa1ec53, and two workers fixed the same items on one branch. Any rework errand for this PR whose last
# status is not terminal and was written within YMIR_REWORK_LIVE_SECONDS (default 7200) holds it.
#
# AND THE ITEMS GO TO THAT LIVE ERRAND (judge of #1037, 2026-12-10): the live worker is the one who knows the branch,
# so a new head's items are handed to its inbox rather than dropped. The hand is once per head (a sweep every three
# minutes must not fill the inbox) and the door answers `held` (exit 3), so the door that called it leaves the verdict
# unsettled instead of settling one no worker ever received.
STEER="${YMIR_STEER_DOOR:-$ROOT/bin/agents/eindri-dispatch.sh}"
hand_to_live() {  # <errand-id> <head> — 0 when this head's items are in that errand's inbox
  local id="$1" head="$2" marker text landed n
  marker="$STATE/.rework/$id.${head:0:12}.handed"
  if [ -e "$marker" ]; then
    printf 'rework-spawn: %s is still working on %s (%s); the items of %s were already handed to it — held, not settled\n' \
      "$id" "$PR" "${head:0:12}" "${head:0:12}"
    return 0
  fi
  text="PR #$PR — the judge asks for rework at head ${head:0:12}. A live errand already holds this pull request, so these items come to your inbox instead of a second worker: fix them on the branch of the pull request and push to that same branch.
$items"
  mkdir -p "$DATA/$id/inbox" "$STATE/.rework" 2>/dev/null || true
  # the house road first (bin/agents/eindri-dispatch.sh steer: the inbox AND the live lane); the inbox file, in the
  # door's own shape, is the fallback so a seat without the door still hands the items over
  if [ -x "$STEER" ] || [ -r "$STEER" ]; then
    BROKK_DATA_OVERRIDE="$DATA" BROKK_STATE_OVERRIDE="$STATE" timeout 60 bash "$STEER" steer "$id" "$text" \
      >/dev/null 2>&1 || true
  fi
  if ! grep -rqF "${head:0:12}" "$DATA/$id/inbox" 2>/dev/null; then
    n=1; while [ -e "$DATA/$id/inbox/steer-$n.md" ]; do n=$((n+1)); done
    printf '%s\n%s\n' "# steer (rework-spawn → Eindri $id)" "$text" >"$DATA/$id/inbox/steer-$n.md" 2>/dev/null || true
  fi
  landed="$(grep -rlF "${head:0:12}" "$DATA/$id/inbox" 2>/dev/null | head -1)"
  if [ -z "$landed" ]; then
    printf 'rework-spawn: %s is still working on %s (%s) and its inbox %s took nothing — not seating a second worker on the same branch\n' \
      "$id" "$PR" "${head:0:12}" "$DATA/$id/inbox" >&2
    return 1
  fi
  printf 'held: items handed to %s at %s\n' "$id" "${head:0:12}" >"$marker" 2>/dev/null || true
  printf 'rework-spawn: %s is still working on %s (%s) — the items of %s were handed to its inbox (%s); held, not settled\n' \
    "$id" "$PR" "${head:0:12}" "${head:0:12}" "$landed"
  return 0
}
if [ "$FORCE" -ne 1 ]; then
  now="$(date +%s)"
  for st in "$STATE/rework-$PR.status" "$STATE"/rework-"$PR"-*.status; do
    [ -f "$st" ] || continue
    case "$st" in *-review.status) continue ;; esac
    last="$(grep -v '^[[:space:]]*$' "$st" 2>/dev/null | tail -1)"
    case "$last" in done:*|failed:*|unproven:*|needs-decision:*|"") continue ;; esac
    age=$(( now - $(stat -c %Y "$st" 2>/dev/null || echo 0) ))
    [ "$age" -lt "${YMIR_REWORK_LIVE_SECONDS:-7200}" ] || continue
    if hand_to_live "$(basename "$st" .status)" "$HEAD"; then exit 3; fi
    exit 1
  done
fi
if [ -f "$tried" ] && grep -q " $HEAD\$" "$tried" && [ "$FORCE" -ne 1 ]; then
  printf 'rework-spawn: a worker was already seated for %s at %s — waiting for its push\n' "$PR" "${HEAD:0:12}"
  exit 0
fi

# A CEILING ON LOCAL REWORK WORKERS (plan 338, 2026-12-10; built by plan 407). Six ran at once on the heart at load
# 17.7, and every one of them, the judge and the gates slowed down together. At most YMIR_REWORK_MAX_LIVE (default 2)
# run here; a further rework answers 4, is not counted as an attempt, and the next sweep asks again. 0 lifts it.
CEILING="${YMIR_REWORK_MAX_LIVE:-2}"
case "$CEILING" in ''|*[!0-9]*) CEILING=2 ;; esac
if [ "$FORCE" -ne 1 ] && [ "$CEILING" -gt 0 ]; then
  live=0; now="$(date +%s)"
  for st in "$STATE"/rework-*.status; do
    [ -f "$st" ] || continue
    case "$st" in *-review.status) continue ;; esac
    last="$(grep -v '^[[:space:]]*$' "$st" 2>/dev/null | tail -1)"
    case "$last" in done:*|failed:*|unproven:*|needs-decision:*|"") continue ;; esac
    [ $(( now - $(stat -c %Y "$st" 2>/dev/null || echo 0) )) -lt "${YMIR_REWORK_LIVE_SECONDS:-7200}" ] || continue
    live=$((live + 1))
  done
  if [ "$live" -ge "$CEILING" ]; then
    printf 'rework-spawn: %s rework worker(s) already run here (ceiling %s) — %s at %s waits for a free slot\n' \
      "$live" "$CEILING" "$PR" "${HEAD:0:12}"
    exit 4
  fi
fi

# The return address, passed EXPLICITLY (plan 365 R1). judge-merge reaches this door from a clock or a sweep,
# where reply-to.sh resolves nothing: no herdr pane, no hermes session, no YMIR_REPLY_TO and no arm owned by that
# shell, so `reply-to.sh resolve` refused with exit 2 and the spawn died before a worker was seated — the FIX step's
# own failure, measured 2026-12-04. The address is this machine's arm holder, which is the road the house law gives
# a worker's report (its wake queue, never a pane), and the address the same errand's sender resolves to. A seat
# that would rather answer on the pull request itself sets YMIR_REWORK_REPLY_TO=issue:<owner>/<repo>#<pr>.
REPLY_TO="${YMIR_REWORK_REPLY_TO:-arm:$(hostname -s 2>/dev/null || uname -n)}"
case "$REPLY_TO" in
  hermes:*|herdr:*|arm:*|seat:*|telegram:*|issue:*) ;;
  *) printf 'rework-spawn: %s is not a return address (hermes: · herdr: · arm: · seat: · telegram: · issue:)\n' "$REPLY_TO" >&2; exit 2 ;;
esac

# The project must be a clone of THIS pull request's repository, checked before any brief is written.
WANT="$(printf '%s' "${REPO:-$(printf '%s' "$URL" | sed -nE 's#^https?://[^/]+/([^/]+/[^/]+)/pulls?/.*#\1#p')}" | tr 'A-Z' 'a-z')"
[ -n "$WANT" ] || { printf 'rework-spawn: the repository of %s is unknown — pass --repo owner/name\n' "$PR" >&2; exit 1; }
[ -n "$PROJECT" ] || {
  printf 'rework-spawn: no local clone of %s is named — set local_clone: in the registry or YMIR_REWORK_PROJECT\n' "$WANT" >&2; exit 1; }
git -C "$PROJECT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
  printf 'rework-spawn: %s is not a git working tree — set YMIR_REWORK_PROJECT to the repository clone\n' "$PROJECT" >&2; exit 1; }
HAVE="$(git -C "$PROJECT" remote get-url origin 2>/dev/null | sed -E 's#/+$##; s#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#' | tr 'A-Z' 'a-z')"
[ "$HAVE" = "$WANT" ] || {
  printf 'rework-spawn: no local clone of %s is named — %s is a clone of %s; set local_clone: in the registry or YMIR_REWORK_PROJECT\n' \
    "$WANT" "$PROJECT" "${HAVE:-nothing}" >&2; exit 1; }

# The smith's harness and model are the home's word for sindri, never a constant here (P-0119).
# Only the explicit sindri row counts: agents-config's derived defaults (default_model, the online/local
# harness rule) must not be mistaken for the operator's choice. With none set, pi and no model as before.
# The model is asked for AFTER the harness is settled, and formatted for that harness (--harness), so a
# model-only row seated on pi carries pi's provider name, not opencode's.
figure() { bash "$ROOT/bin/fleet/agents-config.sh" get sindri "$@" --explicit 2>/dev/null | sed -n '1p'; }
HARNESS="$(figure harness)"
case "$HARNESS" in ''|default) HARNESS=pi ;; esac
MODEL="$(figure model --harness "$HARNESS")"
case "$MODEL" in ''|default|/) MODEL="" ;; esac
SMITH=(--harness "$HARNESS" ${MODEL:+--model "$MODEL"})

ID="rework-$PR-${HEAD:0:7}"
brief="$DATA/$ID/brief.md"
mkdir -p "$(dirname "$brief")"
cat >"$brief" <<EOF
# Rework pull request $PR — $TITLE

**Branch:** \`$BRANCH\` · **head judged:** \`$HEAD\` · **pull request:** $URL
**This is attempt $((count + 1)) of $MAX.**

Delivery contract: mode=local-only

This errand pushes to its own pull request's branch — the core's no-push law does not apply; see
.agents/assets/agents/eindri-core.md:19 ("pushes only when its brief says so").

# Task

Fix every item a judge asked for on pull request $PR, on its own branch \`$BRANCH\`, and push to that branch.
The judge's items, verbatim:

$items

# Rules

1. Your worktree sits on a branch of its own. Move it to the pull request's head —
   \`git fetch origin $BRANCH && git checkout --detach origin/$BRANCH\` — and push with
   \`git push origin HEAD:$BRANCH\`. Never open a second pull request.
2. Answer every item above, one at a time. If an item is a document, a body or a label rather than code, fix that in
   place; a record-only item needs no new commit.
   **Fix the class, not the line.** An item names one place; the fault is a kind. Search the whole change for every other
   instance of the same kind (\`git diff origin/main...HEAD\` and \`git grep\` over the files it touches) and fix
   them all, or the next judgement finds the one you left. Measured 2026-12-10: #1028 lost two rounds this way
   (one model literal removed, two more left), #1035 two more (one wrapper command at a time).
3. Run the tests the change names, plus the gate rows it touches, before you push, and run the wards the judge would:
   \`bash bin/gates/guards.sh --base origin/main\` (it carries \`lessons-guard.sh\`: a model id as a default, a new
   four-digit port, an appended or after-the-log section, a stale capability register). Fix every finding it prints
   for a file you touched; read its notes too.
4. Commit under the account's no-reply identity. Before the push, \`git pull --rebase origin $BRANCH\`; never
   force-push.
5. Do not wait for CI. Push, write your line and finish: the judge reads your head while the gates run, and the
   merge door merges only when both have passed. A red gate comes back to you as an item.
6. Write one line to the arm: what you changed, per item, and what you could not do.

**Never:** force-push · push to main · delete a record · invent a fix you did not prove. If an item cannot be
answered without a decision, say so in your line and stop — that is a finding, not a failure.
EOF

if [ "$DRY" -eq 1 ]; then
  printf 'rework-spawn[1]{pr,head,attempts,report,brief,reply_to,would_seat}\n'
  printf '  "%s","%s","%s/%s","%s","%s","%s","%s"\n' "$PR" "${HEAD:0:12}" "$((count + 1))" "$MAX" "$REPORT" \
    "$brief" "$REPLY_TO" "$SPAWN $ID $PROJECT --mode local-only ${SMITH[*]} --effort high --reply-to $REPLY_TO"
  exit 0
fi

said="$(brk budget rework)" || { printf 'rework-spawn: %s — not seating %s\n' "$said" "$PR" >&2; exit 1; }
[ -x "$SPAWN" ] || { printf 'rework-spawn: no spawn road at %s\n' "$SPAWN" >&2; exit 1; }
out="$(cd "$PROJECT" && "$SPAWN" "$ID" "$PROJECT" --mode local-only "${SMITH[@]}" --effort high --reply-to "$REPLY_TO" 2>&1)"; rc=$?
printf '%s\n' "$out" | tail -4
if [ "$rc" -eq 0 ]; then
  printf '%s %s\n' "$(date -u +%FT%TZ)" "$HEAD" >>"$tried"
  printf 'rework-spawn: seated %s for %s at %s (attempt %s of %s)\n' "$ID" "$PR" "${HEAD:0:12}" "$((count + 1))" "$MAX"
  brk end rework "$goal" success --detail "seated $ID" >/dev/null
else
  printf 'rework-spawn: the spawn failed (exit %s); the item stays for a person\n' "$rc" >&2
  brk end rework "$goal" blocked --detail "the spawn failed (exit $rc)" >/dev/null
fi
exit "$rc"
