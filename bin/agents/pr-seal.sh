#!/usr/bin/env bash
# pr-seal.sh — the seat's own PR is sealed by the seat, and the word arrives through Gná.
#
# The Allfather's word (plan 190 §1): *"The arm holder ALWAYS NEED TO GET A
# NOTIFICATION IN THRU THE ARM on when a PR are done. And merge that PR directly.
# Otherwise main will move and merge will have conflicts."*
#
# The reversal is narrow, and the narrowness is the safety. A PR is sealed by THIS
# seat only when all six conditions hold (RULES/08, its 2026-11-05 amendment):
#
#   1 whose PR     the SEAT'S OWN — opened by this seat or an Eindri it dispatched.
#                  Another hand's PR is NEVER merged here.
#   2 what state   CI green, and no conflicts
#   3 who          the seat's agent (one agent, on its own machine) —
#                  never a worker, never a timer alone: the arm wakes the seat
#   4 one open PR  this seat has exactly ONE open PR, and it is this one
#   5 the record   one Runes entry naming PR, head and merge commit
#   6 the brake    state/.seal-hold absent
#
# Usage:
#   pr-seal.sh watch [--quiet]   judge every open PR by this credential; for each
#                                PR that holds 1–4 and 6, raise ONE wake line into
#                                state/.wake-queue naming the PR, its head, its
#                                checks and the exact merge command
#   pr-seal.sh seal <n>          re-check all six IMMEDIATELY, then
#                                gh pr merge <n> --squash --delete-branch (a PR stacked on its
#                                branch is retargeted to its base first — plan 410),
#                                carve one Runes entry, print the merge commit
#   pr-seal.sh seal <n> --repo <owner/repo> --head <sha> [--review <id>]
#                                THE JUDGE'S ROAD (RULES/08, 2026-11-21): any PR in the
#                                house's repositories whose head the judge APPROVED.
#                                Ownership and the one-open-PR count do not apply; in
#                                their place, at the instant of the merge: the repo is
#                                the registry's, gh acts as its owner, the head is the
#                                approved head, every check SUCCESS and none pending,
#                                mergeable, no draft, no `hold` label, no .seal-hold.
#                                Method from bin/forge/merge-method.sh, a written body
#                                (never GitHub's default trailers), --match-head-commit.
#
#   pr-seal.sh own <n> --repo <owner/repo> --head <sha>
#                                THE AUTHOR'S ROAD (RULES/08, 2026-12-05, at the Allfather's word:
#                                "reviewers and pr workers need to be able to do that"): a worker
#                                merges its OWN clean PR. Only where the registry grants it
#                                (warden-policy.py author-merges: posture direct-PR, or the row's
#                                author_merge: true), only a PR whose head branch is
#                                `eindri/<errand>` of an errand this machine launched, run from a
#                                checkout standing on that branch, of an errand whose mode is direct-PR, and only
#                                at the head the worker names. Every other check is the judge's:
#                                the house's repository, the operator's login, every check green and
#                                none pending, mergeable, no draft, no `hold` label, no
#                                .seal-hold. It carves a Runes entry and queues a wake, so the arm
#                                reviews what merged. main is never pushed to: only gh merges.
#
#   pr-seal.sh operator <n> --repo <owner/repo> --head <sha>
#                                THE OPERATOR'S ROAD (plan 401, 2026-12-08, at the Allfather's word:
#                                "somebody needs to merge also"): the operator's own click on Seal in
#                                Glitnir (Hlidskjalf's Reviews gate) IS the approval, and the merge
#                                happens at once. Every check of the judge's road still holds at the
#                                instant of the merge: the house's repository, gh acting as the
#                                operator's own login, the head he saw, every check green and none
#                                pending, mergeable, no draft, no `hold` label, no .seal-hold. Never
#                                forced. One Runes entry, and a wake so the arm knows what landed.
#
# Exit: 0 judged / sealed · 1 a condition failed or gh failed (the finding is
# printed and named) · 2 usage · 3 something is ready and the seat must act ·
# 4 (judge's road only) not now — pending, held or unreadable; the same approval
# may be tried again on the same head.
#
# It never retries blindly: a refusal names the failing condition and stops. The
# wake is idempotent per (PR, head sha) — the flood brake this house already paid
# for — so a second `watch` in the same minute raises nothing new.
set -u
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/../forge/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
hoard_state_dir YMIR_STATE_DIR
# The brake, the wake queue and the seat's own records are the HOUSE's, never the
# harness's private machine-state: BROKK_STATE_OVERRIDE points at pi's continuity
# dir, where no `.seal-hold` could ever be found (and no wake ever drained).
STATE="$YMIR_STATE_DIR"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
# THE MERGE HELPER COMES FROM THIS SCRIPT'S OWN TREE (2026-12-14), never from $ROOT: $ROOT honours
# BROKK_ROOT_OVERRIDE, and a stale override sourced an OLD merge-method.sh with no delete_branch_flag
# ("command not found", the branch kept, and on the seat's road the merge itself skipped) and no MERGE_GH or
# repo argument (the method read from the wrong repo). The helper ships beside this door: every merge reads
# this one copy.
MERGE_METHOD="$SCRIPT_DIR/../forge/merge-method.sh"
HOLD="$STATE/.seal-hold"
QUEUE="$STATE/.wake-queue"
SEEN_DIR="$STATE/pr-seal-seen"
RUNES="${YMIR_RUNES_DOOR:-$SCRIPT_DIR/../records/runes-append.sh}"
WARDEN_POLICY="$SCRIPT_DIR/../forge/warden-policy.py"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,48p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
ACTION="${1:-watch}"; shift || true

# --- who is this seat? -------------------------------------------------------
# The roster renders it at install and every update; it is read, never guessed.
seat_identity() {  # fills SEAT_PRIMARY and SEAT_HOST
  local f="$HOME/.pi/agent/extensions/.ymir-seat"
  SEAT_PRIMARY=""; SEAT_HOST="${YMIR_HOST:-$(hostname -s 2>/dev/null || echo unknown)}"
  if [ -r "$f" ]; then
    SEAT_PRIMARY="$(sed -n 's/^primary=//p' "$f" | head -1)"
    SEAT_HOST="$(sed -n 's/^host=//p' "$f" | head -1)"
  fi
  [ -n "$SEAT_PRIMARY" ] || SEAT_PRIMARY=unnamed
  [ -n "$SEAT_HOST" ] || SEAT_HOST=unnamed
}
seat_identity

# --- the judgement, in one reader -------------------------------------------
# Input: the JSON of one `gh pr list|view --json …` record. Output, one line:
#   <number>\t<head>\t<sha>\t<own|other:reason>\t<green|red:names>\t<mergeable>\t<url>
# The rules are here and nowhere else, so `watch` and `seal` cannot disagree
# about whether a PR may be sealed.
judge_py() {  # <json-file> — the gh record, read from a file so stdin stays free
  python3 - "$SEAT_HOST" "$SEAT_PRIMARY" "$STATE" "$1" "$ROOT" <<'PY'
import json, os, re, subprocess, sys

host, primary, state, path, root = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]
with open(path) as fh:
    raw = json.load(fh)
prs = raw if isinstance(raw, list) else [raw]
OK = {"SUCCESS", "NEUTRAL", "SKIPPED"}

def own(pr):
    body = pr.get("body") or ""
    pats = [rf"^\s*Arm:\s*{re.escape(host)}\s*$", rf"^\s*Arm:\s*{re.escape(primary)}@{re.escape(host)}\s*$"]
    for line in body.splitlines():
        for p in pats:
            if re.match(p, line, re.I):
                return True, f"marked Arm: {host}"
    head = pr.get("headRefName") or ""
    if head.startswith("eindri/"):
        eid = head[len("eindri/"):].split("/")[0]
        if eid and os.path.exists(os.path.join(state, eid + ".meta")):
            return True, f"an errand this seat dispatched ({head})"
    # Every agent shares the operator's GitHub login, so authorship cannot decide
    # ownership: a branch that exists in THIS clone is this seat's own work; one
    # that arrived only as a peer's remote ref is not. Cheap, and it fails closed.
    if head:
        try:
            rc = subprocess.run(["git", "-C", root, "show-ref", "--verify", "--quiet", "refs/heads/" + head],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
            if rc == 0:
                return True, f"a branch of this clone ({head})"
        except Exception:
            pass
    return False, "no Arm marker, no errand of this seat, and no local branch — another hand's PR"

def checks(pr):
    # ONE ROW PER NAME, THE NEWEST (2026-12-12). A head's checks answer to its sha, and a mend that
    # only rewrites the body leaves the old red suite in the rollup beside the new green one — the
    # seal then refuses a green head for ever. GitHub shows the newest row; so does this door.
    newest = subprocess.run([sys.executable, os.path.join(root, "bin/forge/check-rollup.py"), "latest"],
                            input=json.dumps(pr.get("statusCheckRollup") or []),
                            capture_output=True, text=True)
    roll = json.loads(newest.stdout) if newest.returncode == 0 and newest.stdout.strip() else (pr.get("statusCheckRollup") or [])
    if not roll:
        return False, "no checks reported"
    bad, names = False, []
    for c in roll:
        kind = c.get("__typename")
        if kind == "StatusContext":
            st = (c.get("state") or "").upper()
            if st not in ("SUCCESS",):
                bad = True; names.append(f"{c.get('context') or '?'}={st.lower()}")
        else:
            st = (c.get("status") or "").upper()
            con = (c.get("conclusion") or "").upper()
            if st != "COMPLETED" or con not in OK:
                bad = True; names.append(f"{c.get('name') or '?'}={con.lower() or st.lower()}")
    if bad:
        return False, ", ".join(names)
    return True, ", ".join((c.get("name") or c.get("context") or "?") for c in roll)

def merge(pr):
    """No CONFLICT is the condition; drought of nothing else is invented here.

    CONFLICTING/DIRTY is a conflict. BLOCKED (branch protection), DRAFT and an
    UNKNOWN mergeable are refusals too — a merge GitHub will reject is not a seal.
    BEHIND is NOT a conflict: the base moving is the very reason this law exists,
    and refusing it would make the seal impossible in a busy repo.
    """
    m = pr.get("mergeable") or "UNKNOWN"
    s = pr.get("mergeStateStatus") or "UNKNOWN"
    if m in ("CONFLICTING",):
        return False, f"mergeable={m}"
    if s in ("DIRTY", "BLOCKED", "DRAFT"):
        return False, f"mergeStateStatus={s}"
    if m == "UNKNOWN" or s == "UNKNOWN":
        return False, f"mergeable={m}/mergeStateStatus={s} (GitHub has not decided yet)"
    return True, f"{m}/{s}"

for pr in prs:
    is_own, why_own = own(pr)
    green, why_ci = checks(pr)
    ok_merge, why_merge = merge(pr)
    print("\t".join([
        str(pr.get("number") or "?"),
        pr.get("headRefName") or "?",
        (pr.get("headRefOid") or "")[:12] or "?",
        ("own:" + why_own) if is_own else ("other:" + why_own),
        ("green:" + why_ci) if green else ("red:" + why_ci),
        ("clean:" + why_merge) if ok_merge else ("conflict:" + why_merge),
        pr.get("url") or "",
    ]))
PY
}

# THE BRAKE CARRIES ITS OWN EXPIRY (plan 439): state/.seal-hold is read through bin/forge/seal-hold-lib.sh, so an
# expired hold no longer refuses every merge for weeks; a key=value file names reason, owner and expires.
. "$SCRIPT_DIR/../forge/seal-hold-lib.sh"
hold_reason() {  # 0 when held (prints why), 1 when the brake is clear or expired
  seal_hold_reason "$HOLD"
}
hold_list() {  # print the hold, or say none, with its owner and expiry
  local info
  info="$(seal_hold_info "$HOLD")"
  printf 'hold[1]{state,reason,owner,expires}:\n'
  printf '  "%s","%s","%s","%s"\n' "$(printf '%s' "$info" | cut -d'|' -f1)" "$(printf '%s' "$info" | cut -d'|' -f2)" \
    "$(printf '%s' "$info" | cut -d'|' -f3)" "$(printf '%s' "$info" | cut -d'|' -f4)"
}

main_red_reason() {  # <gh-cmd> <repo-or-empty> — 0 when a main-red issue is open (plan 445)
  local g="$1" repo="${2-}" out
  if [ -n "$repo" ]; then
    out="$( "$g" issue list -R "$repo" --label main-red --state open --json number --jq '.[0].number // empty' 2>/dev/null || true)"
  else
    out="$( cd "$ROOT" && "$g" issue list --label main-red --state open --json number --jq '.[0].number // empty' 2>/dev/null || true)"
  fi
  [ -n "$out" ] || return 1
  printf '#%s' "$out"
  return 0
}

# --- the Runes entry, carved once per seal ----------------------------------
carve_runes() {  # <n> <head> <sha> <merge-commit>
  if [ ! -x "$RUNES" ]; then
    printf 'error: the ledger door %s is missing — a seal with no Runes entry is not a seal\n' "$RUNES" >&2
    return 1
  fi
  "$RUNES" "$SEAT_PRIMARY@$SEAT_HOST" pr-seal --message \
    "sealed PR #$1 (head $2 at $3) -> merge commit $4, through the arm: eyes pr-seal.sh seal" >/dev/null
}

# --- a merged candidate (plan 434) -------------------------------------------
# When the merged branch is this machine's RULES/59 candidate, its marker is cleared here and every arm holder is
# told the command. Any other branch does nothing. It never changes a seal that already happened.
candidate_landed() {  # <branch> [<owner/repo>]
  [ -x "$SCRIPT_DIR/../engine/runtime-candidate.sh" ] || return 0
  "$SCRIPT_DIR/../engine/runtime-candidate.sh" landed "$1" ${2:+--repo "$2"} 2>/dev/null || true
}

# --- watch ------------------------------------------------------------------
watch() {
  local quiet=0 rows row num head sha own_v ci_v merge_v url own_ok ci_ok merge_ok tmp
  local own_count=0 ready=0 hold=""
  for a in "$@"; do [ "$a" = "--quiet" ] && quiet=1; done
  command -v gh >/dev/null 2>&1 || { printf 'error: gh is not installed — the PR list cannot be read\n' >&2; return 1; }
  tmp="$(mktemp)"; trap 'rm -f "$tmp"' RETURN
  if ! (cd "$ROOT" && gh pr list --author @me --state open \
      --json number,headRefName,headRefOid,title,url,mergeable,mergeStateStatus,statusCheckRollup,body >"$tmp" 2>/dev/null); then
    printf 'error: could not read the open PRs (gh pr list failed)\n' >&2
    return 1
  fi
  rows="$(judge_py "$tmp")"
  rows="$(printf '%s\n' "$rows" | grep -v '^[[:space:]]*$' || true)"
  if [ -z "$rows" ]; then
    [ "$quiet" = 1 ] || printf 'pr-seal[1]{finding,detail}:\n  "no open PR","this credential authors none — nothing to seal"\n'
    return 0
  fi
  hold="$(hold_reason || true)"
  # the one-open-PR count is measured ONCE, before any verdict is printed
  while IFS=$'\t' read -r num head sha own_v ci_v merge_v url; do
    case "$own_v" in own:*) own_count=$((own_count + 1)) ;; esac
  done <<<"$rows"

  printf 'pr-seal[%s]{pr,head,ci,merge,verdict}\n' "$(printf '%s\n' "$rows" | grep -c .)"
  while IFS=$'\t' read -r num head sha own_v ci_v merge_v url; do
    [ -n "$num" ] || continue
    own_ok=0; ci_ok=0; merge_ok=0
    case "$own_v" in own:*) own_ok=1 ;; esac
    case "$ci_v" in green:*) ci_ok=1 ;; esac
    case "$merge_v" in clean:*) merge_ok=1 ;; esac
    local verdict why
    if [ "$own_ok" = 0 ]; then
      verdict="NOT OURS"; why="${own_v#other:}"
    elif [ -n "$hold" ]; then
      verdict="HELD"; why="state/.seal-hold: $hold"
    elif [ "$ci_ok" = 0 ]; then
      verdict="RED"; why="${ci_v#red:}"
    elif [ "$merge_ok" = 0 ]; then
      verdict="CONFLICTED"; why="${merge_v#conflict:}"
    elif [ "$own_count" -gt 1 ]; then
      verdict="QUEUE"; why="this seat has $own_count open PRs — the one-open-PR rule refuses a second seal"
    else
      verdict="SEAL"; why="all six conditions hold — the seat merges now"
    fi
    printf '  "%s","%s","%s","%s","%s"\n' "#$num" "$head" "${ci_v%%:*}" "${merge_v%%:*}" "$verdict"
    # A GREEN PR THE MERGE DOOR HOLDS FOR THE ALLFATHER MUST NOT WAKE THE SEAT TO SEAL IT (P-0141). The green-PR
    # notice reads the same merge tier the door reads before it tells anyone to seal.
    if [ "$verdict" = "SEAL" ]; then
      local _repo _tier _twhy _tact _trow
      _repo="$(printf '%s' "$url" | sed -nE 's#^https?://[^/]+/([^/]+/[^/]+)/pulls?/.*#\1#p')"
      _trow="$(python3 "$ROOT/bin/forge/merge-tier.py" "$num" ${_repo:+--repo "$_repo"} 2>/dev/null || true)"
      _tier="$(printf '%s' "$_trow" | cut -f1)"; _twhy="$(printf '%s' "$_trow" | cut -f2)"; _tact="$(printf '%s' "$_trow" | cut -f3)"
      if [ -z "$_tier" ] || [ "$_tact" != "merge" ]; then
        verdict="HELD"; why="held for the Allfather's seal (${_tier:-unknown} tier${_twhy:+: $_twhy})"
      fi
    fi
    if [ "$verdict" = "SEAL" ]; then
      local marker="$SEEN_DIR/$num.$sha"
      if [ -e "$marker" ]; then
        [ "$quiet" = 1 ] || printf '  wake: already raised for #%s at %s — one wake per head\n' "$num" "$sha"
      else
        mkdir -p "$SEEN_DIR" 2>/dev/null || true
        printf 'PR #%s (%s at %s) is green and conflict-free — the seat seals it now: bin/agents/pr-seal.sh seal %s\n' \
          "$num" "$head" "$sha" "$num" >>"$QUEUE"
        printf 'pr-seal-wake: PR #%s head %s checks %s merge %s cmd "bin/agents/pr-seal.sh seal %s"\n' \
          "$num" "$head" "${ci_v#green:}" "${merge_v#clean:}" "$num" >>"$SEEN_DIR/$num.$sha"
        ready=$((ready + 1))
      fi
    else
      [ "$quiet" = 1 ] || printf '  why: #%s %s\n' "$num" "$why"
    fi
  done <<<"$rows"
  [ "$ready" -gt 0 ] && return 3
  return 0
}

# --- seal -------------------------------------------------------------------
seal() {
  local n=${1-} json rows own_v ci_v merge_v num head sha url hold own_count tmp own_tmp mr
  [ -n "$n" ] || { printf 'error: seal needs a PR number\nhelp: pr-seal.sh seal <n>\n' >&2; return 2; }
  case "$n" in ''|*[!0-9]*) printf 'error: <%s> is not a PR number\n' "$n" >&2; return 2 ;; esac
  command -v gh >/dev/null 2>&1 || { printf 'error: gh is not installed\n' >&2; return 1; }

  if hold="$(hold_reason)"; then
    printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","the brake","state/.seal-hold is present: %s"\n' "$n" "$hold"
    printf 'seal-refused: the seat merges nothing while state/.seal-hold exists — remove it only by the Allfather'"'"'s word\n' >&2
    return 1
  fi
  if mr="$(main_red_reason gh "")"; then
    printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","main is red","main is red (%s) — merges are blocked until main is green"\n' "$n" "$mr"
    printf 'seal-refused: main is red (%s) — a red main is fixed before anything merges into it\n' "$mr" >&2
    return 1
  fi

  tmp="$(mktemp)"; trap 'rm -f "$tmp"' RETURN
  if ! (cd "$ROOT" && gh pr view "$n" \
      --json number,headRefName,headRefOid,title,url,mergeable,mergeStateStatus,statusCheckRollup,body >"$tmp" 2>/dev/null); then
    printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","unknown PR","gh pr view failed — nothing was merged"\n' "$n"
    return 1
  fi
  rows="$(judge_py "$tmp")" || { printf 'error: the PR record could not be judged\n' >&2; return 1; }
  IFS=$'\t' read -r num head sha own_v ci_v merge_v url <<<"$rows"

  case "$own_v" in
    own:*) ;;
    *) printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","not ours","%s"\n' "$n" "${own_v#other:}"
       printf 'seal-refused: another hand'"'"'s PR is that hand'"'"'s to tend — this seat never merges it\n' >&2
       return 1 ;;
  esac

  # the one-open-PR rule, counted at the same instant as the seal
  own_tmp="$(mktemp)"
  (cd "$ROOT" && gh pr list --author @me --state open --json number,headRefName,body >"$own_tmp" 2>/dev/null) || true
  own_count="$(judge_py "$own_tmp" | awk -F'\t' '$4 ~ /^own:/ {n++} END{print n+0}')"
  rm -f "$own_tmp"
  if [ "${own_count:-0}" -gt 1 ]; then
    printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","one-open-PR","this seat has %s open PRs — seal or clear the others first"\n' "$n" "$own_count"
    return 1
  fi

  case "$ci_v" in
    green:*) ;;
    *) printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","CI not green","%s"\n' "$n" "${ci_v#red:}"
       printf 'seal-refused: a red PR is never merged, under any flag\n' >&2
       return 1 ;;
  esac
  case "$merge_v" in
    clean:*) ;;
    *) printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","conflicts","%s"\n' "$n" "${merge_v#conflict:}"
       printf 'seal-refused: a conflicted PR is never merged — rebase it first\n' >&2
       return 1 ;;
  esac

  printf 'sealing[1]{pr,head,sha,checks}:\n  "#%s","%s","%s","%s"\n' "$n" "$head" "$sha" "${ci_v#green:}"
  if ! (cd "$ROOT" && . "$MERGE_METHOD"; _f="$(merge_flag_for_pr "$n")"; refuse_squash_of_gather "$n" "$_f" && _d="$(delete_branch_flag "$n")" && gh pr merge "$n" "$_f" ${_d:+"$_d"} >/dev/null 2>&1); then
    printf 'seal-failed[1]{pr,detail}:\n  "#%s","gh pr merge did not succeed — nothing was claimed; read the PR and retry by hand"\n' "$n" >&2
    return 1
  fi
  local merge_commit=""
  merge_commit="$(cd "$ROOT" && gh pr view "$n" --json mergeCommit -q '.mergeCommit.oid' 2>/dev/null | tr -d '[:space:]')"
  [ -n "$merge_commit" ] || merge_commit=unknown
  carve_runes "$n" "$head" "$sha" "$merge_commit" || printf 'warn: PR #%s merged, but the Runes entry could not be carved — record it by hand\n' "$n" >&2
  # the well remembers what landed, and each fix note's cause and fix (plan 350 E); a well that does
  # not answer queues the write, and never holds the seal
  [ -x "$ROOT/bin/records/well-write.sh" ] && (cd "$ROOT" && timeout 120 bash bin/records/well-write.sh merged "$n" >/dev/null 2>&1) || true
  candidate_landed "$head"
  printf 'sealed[1]{pr,head,merge_commit}:\n  "#%s","%s","%s"\n' "$n" "$head" "$merge_commit"
  printf '%s\n' "$merge_commit"
  return 0
}

# --- the judge's road (RULES/08, its sections appended 2026-11-21) -----------
# Any PR in the house's repositories, merged at once on the judge's APPROVE. Every
# condition is re-read HERE, at the instant of the merge; an approval an hour old is
# evidence of the judgement, never of the gates.
judged_refuse() {  # <n> <condition> <detail> <rc>
  printf 'seal-refused[1]{pr,condition,detail}:\n  "#%s","%s","%s"\n' "$1" "$2" "$3"
  return "$4"
}

# The REAL gh, past the smith shim (2026-11-21, the judge's review of #870). The judge is seated
# like any worker: YMIR_SMITH set, bin/forge/smith-bin first on PATH, the cwd under .yggdrasil/.
# The shim refuses `pr merge` there — rightly, for a hand — so this door, whose own checks above
# ARE the guard on this road, calls the gh behind it. Any tree's shim is skipped (the pin's, a
# worktree's), never a different gh: a test's fake gh ahead of the shim is still the one used.
door_gh() {
  local d cand real
  IFS=: read -ra _gh_dirs <<<"${PATH:-}"
  for d in "${_gh_dirs[@]}"; do
    [ -n "$d" ] && [ -x "$d/gh" ] || continue
    cand="$d/gh"
    real="$(readlink -f "$cand" 2>/dev/null || printf '%s' "$cand")"
    case "$real" in */bin/forge/smith-bin/gh|*/bin/forge/smith-gh|*/bin/forge/road/*) continue ;; esac
    printf '%s' "$cand"; return 0
  done
  return 1
}

seal_judged() {
  # ROAD is `judge` (the default) or `author`; the author's road adds the registry grant and the
  # ownership of the branch, and says so in the merge body, the Runes entry and the wake.
  local ROAD="${SEAL_ROAD:-judge}"
  local n="${1-}" repo="${2-}" want="${3-}" review="${4-}" tmp login owner row
  local num head sha title ci ci_detail held url branch mr
  [ -n "$n" ] || { printf 'error: seal needs a PR number\n' >&2; return 2; }
  case "$n" in *[!0-9]*) printf 'error: <%s> is not a PR number\n' "$n" >&2; return 2 ;; esac
  [ -n "$repo" ] || { printf 'error: the judge'"'"'s road needs --repo <owner/repo>\n' >&2; return 2; }
  case "$want" in ''|*[!0-9a-f]*) printf 'error: the judge'"'"'s road needs --head <the approved sha>\n' >&2; return 2 ;; esac
  local GH
  GH="$(door_gh)" || { judged_refuse "$n" "no gh" "gh is not installed (past the smith shim) — nothing can be read or merged" 4; return; }
  # a repository on a second forge is read and merged through the road's door, which carries no smith rule:
  # this function's own checks are the guard, as they are for the real gh
  if python3 "$SCRIPT_DIR/../forge/forge_road.py" which -R "$repo" >/dev/null 2>&1; then
    GH="$SCRIPT_DIR/../forge/road/gh-door"
  fi

  if hold="$(hold_reason)"; then
    judged_refuse "$n" "the brake" "state/.seal-hold is present: $hold" 4; return
  fi
  if mr="$(main_red_reason "$GH" "$repo")"; then
    judged_refuse "$n" "main is red" "main is red ($mr) — merges are blocked until main is green" 4; return
  fi
  # 1 · the repository is the house's — the registry's git{} blocks, never a guess
  if ! python3 "$WARDEN_POLICY" owns "$repo" >/dev/null 2>&1; then
    judged_refuse "$n" "not the house's" "$repo is not in the registry's git blocks — no merge outside the house" 1; return
  fi
  if [ "$ROAD" = author ]; then
    local _why
    if ! _why="$(python3 "$WARDEN_POLICY" author-merges "$repo" 2>&1)"; then
      judged_refuse "$n" "no author grant" "${_why:-the registry does not let a worker merge its own PR in $repo}" 1; return
    fi
  fi
  # 2 · the hand is the operator's: gh must act as one of the operator's own logins, read from the
  #     home (warden-policy.py operator-logins). Never the repo slug's owner — an organisation owns
  #     its repositories, and the operator merges there under his own login (review of #863).
  owner="${YMIR_MERGE_IDENTITY:-$(python3 "$WARDEN_POLICY" operator-logins 2>/dev/null | tr '\n' ' ')}"
  login="$(GH_REPO="$repo" "$GH" api user --jq .login 2>/dev/null | tr -d '[:space:]')"
  local _lc_login _match=0 _o
  _lc_login="$(printf '%s' "$login" | tr 'A-Z' 'a-z')"
  for _o in $owner; do
    [ -n "$_lc_login" ] && [ "$_lc_login" = "$(printf '%s' "$_o" | tr 'A-Z' 'a-z')" ] && _match=1
  done
  if [ "$_match" != 1 ]; then
    judged_refuse "$n" "wrong identity" "gh acts as '${login:-nobody}', the home names the operator as '${owner:-nobody}' — no merge under another hand" 1; return
  fi
  # 3 · the PR, read now
  tmp="$(mktemp)"
  if ! "$GH" pr view "$n" -R "$repo" \
      --json number,headRefName,headRefOid,title,url,mergeable,mergeStateStatus,statusCheckRollup,isDraft,labels,state >"$tmp" 2>/dev/null; then
    rm -f "$tmp"; judged_refuse "$n" "unreadable" "gh pr view failed for $repo — nothing was merged" 4; return
  fi
  row="$(python3 - "$tmp" "$ROOT" <<'PY'
import json, os, subprocess, sys
p = json.load(open(sys.argv[1]))
ROOT = sys.argv[2]
OK = {"SUCCESS", "NEUTRAL", "SKIPPED"}
# one row per name, the newest (see judge_py's checks()): a body-only mend leaves the old red suite
# in the rollup beside the new green one, and the newest row is the one GitHub shows.
_newest = subprocess.run([sys.executable, os.path.join(ROOT, "bin/forge/check-rollup.py"), "latest"],
                         input=json.dumps(p.get("statusCheckRollup") or []),
                         capture_output=True, text=True)
roll = json.loads(_newest.stdout) if _newest.returncode == 0 and _newest.stdout.strip() else (p.get("statusCheckRollup") or [])
red, pend, names = [], [], []
for c in roll:
    name = c.get("name") or c.get("context") or "?"
    names.append(name)
    if c.get("__typename") == "StatusContext" or ("state" in c and "status" not in c):
        st = (c.get("state") or "").upper()
        if st == "SUCCESS": continue
        (pend if st in ("PENDING", "EXPECTED", "") else red).append(f"{name}={st.lower() or 'pending'}")
    else:
        st = (c.get("status") or "").upper(); con = (c.get("conclusion") or "").upper()
        if st != "COMPLETED": pend.append(f"{name}={st.lower() or 'pending'}")
        elif con not in OK: red.append(f"{name}={con.lower()}")
if not roll: ci, det = "pending", "no checks reported yet"
elif red: ci, det = "red", ", ".join(red)
elif pend: ci, det = "pending", ", ".join(pend)
else: ci, det = "green", ", ".join(names)
labels = [(l.get("name") or "").lower() for l in (p.get("labels") or [])]
m = p.get("mergeable") or "UNKNOWN"; s = p.get("mergeStateStatus") or "UNKNOWN"
print("\t".join([str(p.get("number") or ""), p.get("headRefName") or "", p.get("headRefOid") or "",
                 (p.get("title") or "").replace("\t", " "), ci, det.replace("\t", " "), f"{m}/{s}",
                 "true" if p.get("isDraft") else "false", "true" if "hold" in labels else "false",
                 p.get("url") or "", p.get("state") or "OPEN"]))
PY
)"
  rm -f "$tmp"
  local prstate
  IFS=$'\t' read -r num branch sha title ci ci_detail mstate draft held url prstate <<<"$row"
  [ -n "$num" ] || { judged_refuse "$n" "unreadable" "the PR record could not be judged" 4; return; }
  [ "$prstate" = "OPEN" ] || { judged_refuse "$n" "not open" "the PR is $prstate" 1; return; }
  if [ "$ROAD" = author ]; then
    # the branch is an errand's own: eindri/<id> with a record this machine's arm wrote. Another
    # hand's PR is never merged by this road, and neither is a PR from a branch that is not an errand's.
    local _eid="${branch#eindri/}"; _eid="${_eid%%/*}"
    case "$branch" in
      eindri/?*) ;;
      *) judged_refuse "$n" "not an errand's branch" "the head branch is '$branch'; the author's road merges only eindri/<errand>" 1; return ;;
    esac
    local _meta="$STATE/$_eid.meta"
    [ -e "$_meta" ] || _meta="$STATE/archive/eindri/$_eid.meta"
    [ -e "$_meta" ] \
      || { judged_refuse "$n" "not this seat's errand" "no record of errand '$_eid' on this machine" 1; return; }
    # OWN means the caller's. Three facts must agree: the caller stands in the very worktree the errand
    # record names, that worktree is on the PR's head branch, and a seat that knows its own errand id is
    # that errand. A branch name alone is forgeable (git symbolic-ref); these are still script checks.
    local _wt _top _here _me="${YMIR_ERRAND_ID:-}"
    case "${BROKK_MACHINE_STATE_DIR:-}" in */seats/?*) [ -n "$_me" ] || _me="${BROKK_MACHINE_STATE_DIR##*/}" ;; esac
    local _mode _delivery
    _mode="$(sed -n 's/^mode=//p' "$_meta" | head -1)"
    _delivery="$(sed -n 's/^delivery=//p' "$_meta" | head -1)"
    if [ "$_delivery" != merge ] && [ "$_mode" != direct-PR ]; then
      judged_refuse "$n" "the brief does not say push and merge" "errand '$_eid' has delivery '${_delivery:-${_mode:-none}}'; the author's road needs delivery merge (or legacy mode direct-PR)" 1; return
    fi
    _wt="$(sed -n 's/^worktree=//p' "$_meta" | head -1)"
    _wt="$(realpath -q "${_wt:-/nonexistent}" 2>/dev/null || true)"
    _top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
    _top="$(realpath -q "${_top:-/nowhere}" 2>/dev/null || true)"
    _here="$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [ -z "$_wt" ] || [ "$_wt" != "$_top" ] || [ "$_here" != "$branch" ] || { [ -n "$_me" ] && [ "$_me" != "$_eid" ]; }; then
      judged_refuse "$n" "not your own PR" "run the door from errand '$_eid' itself: its recorded worktree, on '$branch'" 1; return
    fi
  fi
  # 4 · the head is the head the judge approved — a moved head is new work, judged again
  if [ "$sha" != "$want" ]; then
    judged_refuse "$n" "head moved" "approved ${want:0:12}, the PR is now at ${sha:0:12} — the new head is reviewed again" 1; return
  fi
  [ "$draft" = true ] && { judged_refuse "$n" "draft" "a draft is never merged" 4; return; }
  [ "$held" = true ] && { judged_refuse "$n" "hold label" "the PR carries the hold label" 4; return; }
  case "$ci" in
    red) judged_refuse "$n" "red gate" "$ci_detail" 1; return ;;
    pending) judged_refuse "$n" "pending gate" "$ci_detail" 4; return ;;
  esac
  case "$mstate" in
    CONFLICTING/*|*/DIRTY) judged_refuse "$n" "conflicts" "$mstate" 1; return ;;
    */BLOCKED|*/DRAFT|UNKNOWN/*|*/UNKNOWN) judged_refuse "$n" "not mergeable yet" "$mstate" 4; return ;;
  esac

  # 5 · the method, and a written body: never GitHub's default squash text, whose trailers
  #     publish every co-author's mailbox
  local flag subject body
  flag="$(. "$MERGE_METHOD"; MERGE_GH="$GH" merge_flag_for_pr "$n" "$repo")"
  if ! (. "$MERGE_METHOD"; MERGE_GH="$GH" refuse_squash_of_gather "$n" "$flag" "$repo"); then
    judged_refuse "$n" "method" "a gathered batch would be squashed" 1; return
  fi
  if [ "$flag" = --merge ]; then subject="Merge pull request #$n from $branch"; else subject="$title (#$n)"; fi
  if [ "$ROAD" = operator ]; then
    body="$(printf '%s\n\nSealed by the operator'"'"'s own click in Glitnir at head %s and merged at once by the operator'"'"'s road (plan 401): every required check green, mergeable, no hold.\n' \
      "$title" "$sha")"
  elif [ "$ROAD" = author ]; then
    body="$(printf '%s\n\nMerged at head %s by its own author'"'"'s road (RULES/08, 2026-12-05): every required check green, mergeable, no hold; the arm reviews what merged.\n' \
      "$title" "$sha")"
  else
    body="$(printf '%s\n\nApproved by the judge at head %s%s and merged at once by the judge'"'"'s road (RULES/08, 2026-11-21): every required check green, mergeable, no hold.\n' \
      "$title" "$sha" "${review:+ (review $review)}")"
  fi
  printf 'sealing[1]{pr,repo,head,method,checks}:\n  "#%s","%s","%s","%s","%s"\n' "$n" "$repo" "${sha:0:12}" "${flag#--}" "$ci_detail"
  # A PR STACKED ON THIS BRANCH IS MOVED FIRST (plan 410): GitHub closes every open PR whose base is deleted, so
  # each is retargeted to this PR's base before the merge deletes the branch; one that cannot be keeps the branch.
  local del
  # the helper is $MERGE_METHOD, from this script's own tree (see its definition at the top)
  del="$(. "$MERGE_METHOD"; MERGE_GH="$GH" delete_branch_flag "$n" "$repo")"
  if ! "$GH" pr merge "$n" -R "$repo" "$flag" --subject "$subject" --body "$body" \
        --match-head-commit "$sha" ${del:+"$del"} >/dev/null 2>&1; then
    judged_refuse "$n" "merge failed" "gh pr merge did not succeed — nothing is claimed; the next pass re-checks" 4; return
  fi
  local merge_commit
  merge_commit="$("$GH" pr view "$n" -R "$repo" --json mergeCommit -q '.mergeCommit.oid' 2>/dev/null | tr -d '[:space:]')"
  [ -n "$merge_commit" ] || merge_commit=unknown
  if [ -x "$RUNES" ]; then
    "$RUNES" "$SEAT_PRIMARY@$SEAT_HOST" pr-seal --message \
      "$(case "$ROAD" in author) printf 'the author merged its own %s PR #%s at head %s' "$repo" "$n" "$sha" ;; operator) printf 'the operator sealed %s PR #%s at head %s in Glitnir' "$repo" "$n" "$sha" ;; *) printf 'the judge approved %s PR #%s at head %s' "$repo" "$n" "$sha" ;; esac); merged ${flag#--} -> $merge_commit${review:+ (review $review)}" >/dev/null \
      || printf 'warn: PR #%s merged, but the Runes entry could not be carved — record it by hand\n' "$n" >&2
  else
    printf 'warn: PR #%s merged, but the ledger door %s is missing — record it by hand\n' "$n" "$RUNES" >&2
  fi
  [ -x "$ROOT/bin/records/well-write.sh" ] && timeout 120 bash "$ROOT/bin/records/well-write.sh" merged "$n" --repo "$repo" >/dev/null 2>&1 || true
  if [ "$ROAD" = author ]; then
    # the arm reviews what merged: one wake line, naming the PR, the head and the merge commit
    printf 'PR #%s (%s, head %s) was merged by its own author via pr-seal.sh own -> %s — review what landed\n' \
      "$n" "$repo" "${sha:0:12}" "$merge_commit" >>"$QUEUE" 2>/dev/null || true
  elif [ "$ROAD" = operator ]; then
    printf 'PR #%s (%s, head %s) was sealed by the operator in Glitnir via pr-seal.sh operator -> %s — main moved\n' \
      "$n" "$repo" "${sha:0:12}" "$merge_commit" >>"$QUEUE" 2>/dev/null || true
  fi
  candidate_landed "$branch" "$repo"
  printf 'sealed[1]{pr,repo,head,method,merge_commit}:\n  "#%s","%s","%s","%s","%s"\n' "$n" "$repo" "${sha:0:12}" "${flag#--}" "$merge_commit"
  return 0
}

case "$ACTION" in
  watch) watch "$@" ;;
  hold) hold_list ;;
  seal)
    _n="${1-}"; shift || true
    _repo=""; _head=""; _review=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --repo) [ $# -ge 2 ] || { printf 'error: --repo needs a value\n' >&2; exit 2; }; _repo="$2"; shift 2 ;;
        --head) [ $# -ge 2 ] || { printf 'error: --head needs a value\n' >&2; exit 2; }; _head="$2"; shift 2 ;;
        --review) [ $# -ge 2 ] || { printf 'error: --review needs a value\n' >&2; exit 2; }; _review="$2"; shift 2 ;;
        *) printf 'error: unknown seal flag %s\n' "$1" >&2; exit 2 ;;
      esac
    done
    if [ -n "$_head" ] || [ -n "$_repo" ]; then
      seal_judged "$_n" "$_repo" "$_head" "$_review"
    else
      seal "$_n"
    fi ;;
  own)
    # the author's road: SEAL_ROAD is set HERE, never read from the caller's environment
    _n="${1-}"; shift || true
    _repo=""; _head=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --repo) [ $# -ge 2 ] || { printf 'error: --repo needs a value\n' >&2; exit 2; }; _repo="$2"; shift 2 ;;
        --head) [ $# -ge 2 ] || { printf 'error: --head needs a value\n' >&2; exit 2; }; _head="$2"; shift 2 ;;
        *) printf 'error: unknown own flag %s\n' "$1" >&2; exit 2 ;;
      esac
    done
    SEAL_ROAD=author seal_judged "$_n" "$_repo" "$_head" "" ;;
  operator)
    # the operator's road: SEAL_ROAD is set HERE, never read from the caller's environment
    _n="${1-}"; shift || true
    _repo=""; _head=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --repo) [ $# -ge 2 ] || { printf 'error: --repo needs a value\n' >&2; exit 2; }; _repo="$2"; shift 2 ;;
        --head) [ $# -ge 2 ] || { printf 'error: --head needs a value\n' >&2; exit 2; }; _head="$2"; shift 2 ;;
        *) printf 'error: unknown operator flag %s\n' "$1" >&2; exit 2 ;;
      esac
    done
    SEAL_ROAD=operator seal_judged "$_n" "$_repo" "$_head" "" ;;
  *) printf 'error: unknown action %s (watch|hold|seal|own|operator)\nhelp: pr-seal.sh watch | pr-seal.sh hold | pr-seal.sh seal <n> | pr-seal.sh own <n> --repo <r> --head <sha> | pr-seal.sh operator <n> --repo <r> --head <sha>\n' "$ACTION" >&2; exit 2 ;;
esac
exit $?
