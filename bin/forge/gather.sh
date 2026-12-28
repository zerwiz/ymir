#!/usr/bin/env bash
# gather.sh — gather a batch of errand branches into ONE push and ONE PR.
#
# WHY (RULES/08, appended 2026-11-12). The Allfather's word: "if multiple agents are sent out at
# the same time, it's much better to merge the branches locally into one push … so everybody is
# going through the gates." Errands dispatched together (brief mode `batch`) commit on their own
# `eindri/<id>` branches and never push. This door is the helm's one road for the rest, so the
# same steps run the same way every time:
#
#   1 · fetch origin, and make ONE integration worktree from fresh origin/main
#       (through bin/forge/yggdrasil.sh — RULES/08.2);
#   2 · merge each named branch, in the order given, with a merge commit that carries the
#       errand's one-line acclaim. On a CONFLICT it stops, names the branch and the files, and
#       leaves the worktree mid-merge for the helm to resolve there; `--continue <batch>` resumes;
#   3 · run the pre-push gates ONCE (.githooks/pre-push, the same file the hook seats) on the
#       gathered head;
#   4 · push that one branch and open ONE PR whose body lists every errand and its acclaim;
#   5 · record the batch in the well, and append `done: shipped in PR <url>` to each errand's
#       status, so `--finished` never gathers it twice.
#
# Usage:
#   gather.sh <id|branch>… [--dry-run] [--no-pr] [--house <h> --fleet <f>]
#   gather.sh --finished   [--dry-run] [--no-pr] [--house <h> --fleet <f>]
#   gather.sh --continue <batch> [--no-pr] [--house <h> --fleet <f>]
#   gather.sh --list-finished
#
#   <id>      an errand id: gathers branch eindri/<id>, acclaim from state/<id>.status
#   <branch>  any local branch with a slash (a helm branch, e.g. hoenir/quiet-helm-test)
#   --finished       every errand whose last status line is `done:` and says "not pushed",
#                    whose eindri/<id> branch exists here and is not yet on origin/main
#   --dry-run        say what would be merged, merge nothing, push nothing
#   --no-pr          gather, gate and stop: no push, no PR (the helm ships by hand)
#   --candidate      the RULES/59 round (plan 434): gather, gate and push the branch with NO pull request, mark
#                    this machine to stay on it (bin/engine/runtime-candidate.sh) and every other machine over its
#                    own road (bin/engine/candidate-follow.sh enrol-fleet); --plan N names the plan in the marker.
#                    Run with GATHER_REPO at an app clone: the marker names that app (--app) and each tick updates it
#                    with apps.sh update <app> --ref <candidate>.
#   --house/--fleet  the PR signature (RULES/44); also GATHER_HOUSE / GATHER_FLEET. Never invented.
#
# Env: GATHER_STATE (default the home's state, bin/vault/hoard-lib.sh; then <main checkout>/state) · GATHER_REMOTE (origin) · GATHER_BASE (main)
#      GATHER_SKIP_WELL=1 (tests) · GATHER_GATES (default .githooks/pre-push in the worktree)
#      GATHER_EXPECT_HEAD (ship only this head: the one the caller built and trialled)
#
# Exit: 0 gathered (or would, on --dry-run) · 1 a fault · 2 usage · 3 a merge conflict (named)
#       · 4 the batch changes nothing against the base (its errands already shipped, e.g. squashed)
#       · 5 the head is not GATHER_EXPECT_HEAD.

# card:
#   id: gather
#   does: gather finished errand branches into one push and one pull request
#   when: gather a batch; open one pull request for several errands; batch pr; gather branches; merge many prs
#   run: bin/forge/gather.sh --finished
#   effect: write, network
#   test: .agents/tests/gather.test.sh
# end card
set -u
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
# the bash floor (RULES/05): macOS ships bash 3.2 — re-run under bash >= 4, or say how to get one
[ "${BASH_VERSINFO[0]:-0}" -ge 4 ] || { . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../fleet/ymir-platform.sh" && ymir_bash_floor "$@"; }

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HERE_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# The MAIN checkout: a worktree's common git dir sits inside it.
COMMON="$(git -C "$HERE_ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
MAIN_ROOT="${GATHER_REPO:-$( [ -n "$COMMON" ] && dirname "$COMMON" || printf '%s' "$HERE_ROOT")}"

# A RELEASE IS NOT THE PROJECT (2026-12-14). Run from the pin (`cd ~/ymir-runtime`), the checkout above is a
# release: a clone made to RUN, which holds no eindri/<id> branch, so every errand read "no local branch". The
# project clone is resolved instead — the caller's own working tree when it is a clone of the same repository,
# then the registry's clone (bin/agents/project-target.sh) — or the gather refuses and names the directory.
. "$HERE_ROOT/bin/forge/release-clone-lib.sh"
if [ -z "${GATHER_REPO:-}" ] && release_clone_is_release "$MAIN_ROOT"; then
  _clone="$(release_clone_for "$MAIN_ROOT" "$HERE_ROOT")" || _clone=""
  if [ -z "$_clone" ]; then
    printf 'error: %s is a release (the pin), not the project clone: it holds no eindri/<id> branch\n' "$MAIN_ROOT" >&2
    printf 'help: run bin/forge/gather.sh from the project clone, or set GATHER_REPO=<the clone of %s>\n' "$(release_clone_origin "$MAIN_ROOT")" >&2
    exit 1
  fi
  MAIN_ROOT="$_clone"; unset _clone
fi

# The errands' state is the HOME's (bin/vault/hoard-lib.sh), never the checkout's: a release's state/ is its
# own scratch, and a clone's state/ is only the home's when a symlink happens to make it so.
GATHER_HOARD_STATE=""
if [ -z "${GATHER_STATE:-}" ] && [ -r "$HERE_ROOT/bin/vault/hoard-lib.sh" ]; then
  . "$HERE_ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && { hoard_state_dir GATHER_HOARD_STATE 2>/dev/null || GATHER_HOARD_STATE=""; }
  [ -n "$GATHER_HOARD_STATE" ] && [ -d "$GATHER_HOARD_STATE" ] || GATHER_HOARD_STATE=""
fi
STATE="${GATHER_STATE:-${GATHER_HOARD_STATE:-$MAIN_ROOT/state}}"
REMOTE="${GATHER_REMOTE:-origin}"
BASE="${GATHER_BASE:-main}"
HOUSE="${GATHER_HOUSE:-}"
FLEET="${GATHER_FLEET:-}"

DRY=0; NOPR=0; FINISHED=0; LIST=0; CONTINUE=""; CANDIDATE=0; PLAN=""
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    -h|--help) sed -n '2,42p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --dry-run) DRY=1 ;;
    --no-pr) NOPR=1 ;;
    --candidate) CANDIDATE=1 ;;
    --plan) PLAN="${2-}"; shift ;;
    --finished) FINISHED=1 ;;
    --list-finished) LIST=1 ;;
    --continue) CONTINUE="${2-}"; shift ;;
    --house) HOUSE="${2-}"; shift ;;
    --fleet) FLEET="${2-}"; shift ;;
    -*) printf 'error: unknown flag %s\nhelp: bin/forge/gather.sh --help\n' "$1" >&2; exit 2 ;;
    *) ARGS+=("$1") ;;
  esac
  shift
done

err() { printf 'error: %s\n' "$1" >&2; [ -n "${2:-}" ] && printf 'help: %s\n' "$2" >&2; exit "${3:-1}"; }
g() { git -C "$MAIN_ROOT" "$@"; }
CUTTER="${YMIR_CANDIDATE_ME:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}"
app_id_for_repo() {  # <owner/repo> — the app registry id, empty when it is not an app repository
  local reg="${YMIR_APP_REGISTRY:-$HERE_ROOT/config/app-repos.yaml}"
  [ -r "$reg" ] || reg="$HERE_ROOT/.agents/config/app-repos.yaml"
  [ -r "$reg" ] || return 0
  python3 - "$reg" "$1" <<'PY' 2>/dev/null
import re, sys
reg, want = sys.argv[1], sys.argv[2].lower()
cur = None
for line in open(reg):
    if line.startswith("- id:"):
        cur = line.split(":", 1)[1].strip()
    elif cur and re.match(r"^  git:", line):
        g = dict(re.findall(r"([a-z_]+):\s*([^,}\s]+)", line))
        if f"{g.get('owner')}/{g.get('repo')}".lower() == want:
            print(cur)
            break
PY
}

# GENERATED REGISTERS ARE BUILT, NEVER COMMITTED (plan 443). They are a function of the tree, so
# a merge that stops on them is mended by regenerating and re-reading — never by leaving the helm
# with an empty conflict list.
is_generated_path() {
  # ERE: only a one-folder bin/<folder>/INDEX.md is generated; the nested collab template is not.
  [[ "$1" =~ ^(FEATURES\.md|bin/README\.md|bin/INDEX\.md|bin/[^/]+/INDEX\.md|bin/\.agents/assets/agents/capabilities\.md|\.agents/backend/README\.md|\.agents/assets/agents/capabilities\.md|\.agents/assets/agents/capabilities/[^/]+\.md)$ ]]
}
all_generated_paths() {
  local f
  [ -n "${1:-}" ] || return 1
  for f in $1; do is_generated_path "$f" || return 1; done
  return 0
}
regenerate_generated_in() {  # <worktree>
  local wtp="$1"
  [ -f "$wtp/bin/gates/registers.sh" ] && ( cd "$wtp" && bash bin/gates/registers.sh generate ) >/dev/null 2>&1 || true
  [ -f "$wtp/bin/records/weave-features.sh" ] && ( cd "$wtp" && bash bin/records/weave-features.sh ) >/dev/null 2>&1 || true
  return 0
}
unmerged_files_in() { git -C "$1" diff --name-only --diff-filter=U 2>/dev/null | tr '\n' ' '; }

# plan 290 §3 — the shared law every outward door keeps (bin/forge/warden-lib.sh). A gather pushes a
# branch and opens a PR, so it acts only on the operator's own repository and only as the identity
# this machine names for the duty. `--dry-run` and `--no-pr` write nothing outward, but the repository
# is judged either way: a batch aimed at someone else's tree is refused before any work is done.
. "$HERE_ROOT/bin/forge/warden-lib.sh"
warden_begin gather || err "this machine cannot be named from the fleet registry"
GATHER_REPO_NAME="$(warden_repo_of "$MAIN_ROOT")" || err "$MAIN_ROOT has no readable origin, so the repository a batch would push to is unknown"
WARDEN_REPOS="$GATHER_REPO_NAME"
warden_require_repos "$GATHER_REPO_NAME" || err "this batch would push to $GATHER_REPO_NAME, which is not in the operator's registry (bin/forge/warden-lib.sh rule 2)"

# ── who is finished ─────────────────────────────────────────────────────────
# acclaim_of <id> — the last `done:` line of the errand's status, without the word.
acclaim_of() {
  local f="$STATE/$1.status"
  [ -r "$f" ] || { printf '(no status line)'; return 0; }
  grep -E '^done:' "$f" | tail -1 | sed 's/^done:[[:space:]]*//' | cut -c1-200
}

# base_branch_of <id> — the BASE BRANCH a packet names (plan 293 part 7). A worker that built on
# another UNMERGED branch records that branch in the packet's `base` field (the writer stores the
# `--base` argument verbatim), and the gather merges it first. A base that is `main`, `origin/main`,
# a bare sha, or already reachable from origin/main names no branch to reorder, so nothing is printed.
base_branch_of() {
  local pf="$STATE/handoff/$1.packet" cell
  [ -r "$pf" ] || return 0
  cell="$(python3 - "$pf" <<'PY' 2>/dev/null
import re,sys
try: txt=open(sys.argv[1]).read()
except OSError: sys.exit(0)
m=re.search(r'^packet\[1\]\{[^}]*\}:\s*\n\s*(.*)$', txt, re.M)
if not m: sys.exit(0)
row=re.findall(r'"([^"]*)"', m.group(1))
print(row[3] if len(row)>3 else "")
PY
)"
  case "$cell" in eindri/*) ;; */*) g show-ref --verify --quiet "refs/heads/$cell" || return 0 ;; *) return 0 ;; esac
  g show-ref --verify --quiet "refs/heads/$cell" || return 0
  g merge-base --is-ancestor "$cell" "$REMOTE/$BASE" 2>/dev/null && return 0
  printf '%s' "$cell"
}

# order_by_base — stable order where a branch whose packet names another branch in the set comes
# AFTER that base. A cycle keeps the order given rather than dropping work.
order_by_base() {
  local -a rem=("$@") out=()
  local br bid base i j rj hit moved
  while [ "${#rem[@]}" -gt 0 ]; do
    moved=0
    for i in "${!rem[@]}"; do
      br="${rem[$i]}"; case "$br" in */*) bid="${br#eindri/}";; *) bid="$br"; br="eindri/$br";; esac
      base="$(base_branch_of "$bid")"
      if [ -n "$base" ]; then
        hit=0
        for j in "${!rem[@]}"; do
          rj="${rem[$j]}"; case "$rj" in */*) :;; *) rj="eindri/$rj";; esac
          [ "$rj" = "$base" ] && { hit=1; break; }
        done
        [ "$hit" = 1 ] && continue
      fi
      out+=("${rem[$i]}"); unset 'rem[$i]'; rem=("${rem[@]}"); moved=1; break
    done
    [ "$moved" = 1 ] || { out+=("${rem[@]}"); break; }
  done
  printf '%s\n' "${out[@]}"
}
finished_ids() {
  local f id last
  for f in "$STATE"/*.status; do
    [ -r "$f" ] || continue
    id="$(basename "$f" .status)"
    last="$(grep -v '^[[:space:]]*$' "$f" | tail -1)"
    case "$last" in done:*"not pushed"*) ;; *) continue ;; esac
    g show-ref --verify --quiet "refs/heads/eindri/$id" || continue
    # already on the base? then it shipped some other way
    g merge-base --is-ancestor "eindri/$id" "$REMOTE/$BASE" 2>/dev/null && continue
    printf '%s\n' "$id"
  done
}

if [ "$LIST" = 1 ]; then
  ids="$(finished_ids)"; n="$(printf '%s' "$ids" | grep -c . || true)"
  printf 'finished[%s]{id,branch,acclaim}:\n' "$n"
  while IFS= read -r id; do [ -n "$id" ] && printf '  "%s","eindri/%s","%s"\n' "$id" "$id" "$(acclaim_of "$id" | tr '"' "'")"; done <<<"$ids"
  exit 0
fi

# ── the manifest: one file per batch, so a conflict can be resumed ───────────
GDIR="$STATE/gather"
mkdir -p "$GDIR" || err "cannot write $GDIR"

if [ -n "$CONTINUE" ]; then
  MANIFEST="$GDIR/$CONTINUE.manifest"
  [ -r "$MANIFEST" ] || err "no batch named $CONTINUE" "ls $GDIR"
  BATCH="$CONTINUE"
  WTP="$(grep '^worktree=' "$MANIFEST" | cut -d= -f2-)"
  [ -d "$WTP" ] || err "the batch worktree $WTP is gone" "start the batch again"
  if [ -n "$(git -C "$WTP" diff --name-only --diff-filter=U)" ]; then
    err "conflicts remain in $WTP: $(git -C "$WTP" diff --name-only --diff-filter=U | tr '\n' ' ')" "resolve, git add, git commit, then --continue $BATCH" 3
  fi
  if git -C "$WTP" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
    err "the merge in $WTP is resolved but not committed" "git -C $WTP commit --no-edit, then --continue $BATCH"
  fi
  # the branch the helm just resolved is now merged
  pend="$(grep '^pending=' "$MANIFEST" | head -1 | cut -d= -f2-)"
  if [ -n "$pend" ]; then
    sed -i "0,/^pending=/s//merged=/" "$MANIFEST"
  fi
else
  # resolve what to gather
  if [ "$FINISHED" = 1 ]; then
    while IFS= read -r id; do [ -n "$id" ] && ARGS+=("$id"); done <<<"$(finished_ids)"
  fi
  [ "${#ARGS[@]}" -gt 0 ] || err "nothing to gather" "name errand ids or branches, or pass --finished (see --list-finished)" 2

  # plan 293 part 7 — a branch built on another unmerged branch goes AFTER its base.
  if [ "${#ARGS[@]}" -gt 1 ]; then
    mapfile -t ARGS < <(order_by_base "${ARGS[@]}")
  fi

  # rows: branch<TAB>id<TAB>acclaim
  ROWS=""
  for a in "${ARGS[@]}"; do
    case "$a" in
      */*) br="$a"; id="${a#eindri/}"; [ "$id" = "$a" ] && id="-"
           if [ "$id" = "-" ]; then acc="helm branch"; else acc="$(acclaim_of "$id")"; fi ;;
      *)   br="eindri/$a"; id="$a"; acc="$(acclaim_of "$a")" ;;
    esac
    g show-ref --verify --quiet "refs/heads/$br" || err "no local branch $br" "the errand commits on eindri/<id>; check git branch --list 'eindri/*'"
    case "$ROWS" in *"$br	"*) continue ;; esac
    ROWS="${ROWS}${br}	${id}	${acc}
"
  done

  if [ "$DRY" = 1 ]; then
    n="$(printf '%s' "$ROWS" | grep -c . || true)"
    printf 'gather[%s]{branch,errand,commits_ahead,acclaim}:\n' "$n"
    while IFS=$'\t' read -r br id acc; do
      [ -n "$br" ] || continue
      ahead="$(g rev-list --count "$REMOTE/$BASE..$br" 2>/dev/null || echo '?')"
      printf '  "%s","%s","%s","%s"\n' "$br" "$id" "$ahead" "$(printf '%s' "$acc" | tr '"' "'")"
    done <<<"$ROWS"
    printf 'dry-run: would merge these into one worktree from %s/%s, gate once, push once, open one PR\n' "$REMOTE" "$BASE"
    exit 0
  fi

  if [ "$NOPR" = 0 ] && [ "$CANDIDATE" = 0 ]; then
    [ -n "$HOUSE" ] && [ -n "$FLEET" ] || err "the PR signature needs --house and --fleet (or GATHER_HOUSE/GATHER_FLEET)" "pass them, or --no-pr to gather and gate only"
  fi

  g fetch -q "$REMOTE" "$BASE" || err "could not fetch $REMOTE $BASE"
  BATCH="gather-$(date -u +%Y%m%d-%H%M%S)"
  # Two gathers inside one second share that stamp: the later one takes the next free name.
  stamp="$BATCH"; k=1
  while [ -e "$MAIN_ROOT/.yggdrasil/$BATCH" ] || [ -e "$GDIR/$BATCH.manifest" ] \
    || g rev-parse -q --verify "refs/heads/yggdrasil/$BATCH" >/dev/null; do
    k=$((k+1)); BATCH="$stamp-$k"
  done
  # Plan 339.4: the batch worktree is recorded under road `gather`; `done:` lands in
  # state/<batch>.status once its PR is open, and the reaper removes it when the branch is held.
  out="$(YMIR_WORKTREE_ROAD=gather YMIR_WORKTREE_OWNER="${YMIR_WORKTREE_OWNER:-helm}" \
    bash "$([ -r "$MAIN_ROOT/bin/forge/yggdrasil.sh" ] && echo "$MAIN_ROOT" || echo "$HERE_ROOT")/bin/forge/yggdrasil.sh" create "$BATCH" --repo "$MAIN_ROOT" --base "$REMOTE/$BASE" 2>&1)" \
    || err "could not make the integration worktree: $out"
  WTP="$MAIN_ROOT/.yggdrasil/$BATCH"
  MANIFEST="$GDIR/$BATCH.manifest"
  {
    printf 'batch=%s\nworktree=%s\nbranch=yggdrasil/%s\nbase=%s/%s\n' "$BATCH" "$WTP" "$BATCH" "$REMOTE" "$BASE"
    while IFS=$'\t' read -r br id acc; do [ -n "$br" ] && printf 'todo=%s\t%s\t%s\n' "$br" "$id" "$acc"; done <<<"$ROWS"
  } >"$MANIFEST"
  printf 'gather: batch %s in %s\n' "$BATCH" "$WTP"
fi

# ── merge what is left ──────────────────────────────────────────────────────
while :; do
  line="$(grep '^todo=' "$MANIFEST" | head -1)"
  [ -n "$line" ] || break
  IFS=$'\t' read -r br id acc <<<"${line#todo=}"
  msg="gather: $br — $acc"
  if said="$(git -C "$WTP" merge --no-ff --no-edit -m "$msg" "$br" 2>&1)"; then
    sed -i "0,/^todo=/s//merged=/" "$MANIFEST"
    printf 'gather: merged %s\n' "$br"
  else
    files="$(unmerged_files_in "$WTP")"
    orig_files="$files"
    clean_after_regeneration=0
    # A stop on generated registers (or with no conflicted file, where a hook left regenerated
    # INDEX files staged) is answered by regenerating from the merged tree and reading again.
    if [ -z "$files" ] || all_generated_paths "$files"; then
      regenerate_generated_in "$WTP"
      for f in $files; do
        if is_generated_path "$f" && [ -e "$WTP/$f" ]; then git -C "$WTP" add -- "$f" 2>/dev/null || true; fi
      done
      files="$(unmerged_files_in "$WTP")"
      clean_after_regeneration=1
      if [ -z "$files" ] && [ -n "$orig_files" ] && git -C "$WTP" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
        if git -C "$WTP" commit -q --no-edit >/dev/null 2>&1; then
          sed -i "0,/^todo=/s//merged=/" "$MANIFEST"
          printf 'gather: merged %s — clean after regeneration\n' "$br"
          continue
        fi
      fi
    fi
    sed -i "0,/^todo=/s//pending=/" "$MANIFEST"
    if [ -z "$files" ]; then
      # No conflicted file: a hook or git itself stopped the merge. Its words are the report; nothing is committed
      # past a hook here. The registers were regenerated before this was said.
      reason="the merge was stopped with no conflicted file"
      [ "$clean_after_regeneration" = 1 ] && reason="$reason — clean after regeneration"
      printf 'stopped[1]{branch,reason,worktree}:\n  "%s","%s","%s"\n' "$br" "$reason" "$WTP" >&2
      printf '%s\n' "$said" | tail -20 >&2
      [ "$clean_after_regeneration" = 1 ] && printf 'gather: clean after regeneration\n' >&2
    else
      printf 'conflict[1]{branch,files,worktree}:\n  "%s","%s","%s"\n' "$br" "$files" "$WTP" >&2
    fi
    printf 'help: resolve in %s, git add, git commit --no-edit, then: bin/forge/gather.sh --continue %s\n' "$WTP" "$BATCH" >&2
    exit 3
  fi
done

HEAD_SHA="$(git -C "$WTP" rev-parse HEAD)"
BRANCH="$(grep '^branch=' "$MANIFEST" | cut -d= -f2-)"

# ── a stale base is caught up, not refused at the end (plan 339.1) ──────────
# On 2026-11-20 a batch spent its whole gate run and was then refused by branch-current because
# main had moved while the wards ran. The batch is merge-shaped (every errand enters with a merge
# commit), so the base is caught up the same way: fetch, and merge the moved base INTO the batch.
# A clean merge carries on; a conflict stops exactly like an errand conflict, named, resumable.
# Returns 0 when the base had not moved, 10 when it merged the moved base in.
catch_up() {
  git -C "$WTP" fetch -q "$REMOTE" "$BASE" 2>/dev/null || { printf 'warning: could not fetch %s %s — judging against the base on disk\n' "$REMOTE" "$BASE" >&2; return 0; }
  git -C "$WTP" merge-base --is-ancestor "$REMOTE/$BASE" HEAD 2>/dev/null && return 0
  local behind; behind="$(git -C "$WTP" rev-list --count "HEAD..$REMOTE/$BASE" 2>/dev/null || echo '?')"
  if git -C "$WTP" merge --no-ff --no-edit -m "gather: catch up with $REMOTE/$BASE ($behind commit(s) moved while the batch was gathered)" "$REMOTE/$BASE" >/dev/null 2>&1; then
    printf 'gather: %s/%s had moved %s commit(s) — merged into the batch, not refused\n' "$REMOTE" "$BASE" "$behind"
    return 10
  fi
  files="$(unmerged_files_in "$WTP")"
  if [ -z "$files" ] || all_generated_paths "$files"; then
    regenerate_generated_in "$WTP"
    files="$(unmerged_files_in "$WTP")"
    if [ -z "$files" ] && git -C "$WTP" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 \
       && git -C "$WTP" commit -q --no-edit >/dev/null 2>&1; then
      printf 'gather: %s/%s had moved %s commit(s) — clean after regeneration, merged into the batch\n' "$REMOTE" "$BASE" "$behind"
      return 10
    fi
    [ -z "$files" ] && printf 'gather: %s/%s — clean after regeneration\n' "$REMOTE" "$BASE" >&2
  fi
  printf 'conflict[1]{branch,files,worktree}:\n  "%s/%s","%s","%s"\n' "$REMOTE" "$BASE" "$files" "$WTP" >&2
  printf 'help: the moved base conflicts with the batch — resolve in %s, git add, git commit --no-edit, then: bin/forge/gather.sh --continue %s\n' "$WTP" "$BATCH" >&2
  exit 3
}

# ── the gates, ONCE ─────────────────────────────────────────────────────────
GATES="${GATHER_GATES:-$WTP/.githooks/pre-push}"
[ -r "$GATES" ] || err "no gates at $GATES" "a batch never ships ungated"
run_gates() {
  HEAD_SHA="$(git -C "$WTP" rev-parse HEAD)"
  # this exact head already passed them (an earlier --no-pr pass of this batch): the gate runs once
  grep -qx "gated=$HEAD_SHA" "$MANIFEST" && return 0
  remote_sha="$(git -C "$WTP" rev-parse "$REMOTE/$BASE")"
  printf 'refs/heads/%s %s refs/heads/%s %s\n' "$BRANCH" "$HEAD_SHA" "$BRANCH" "$remote_sha" \
    | ( cd "$WTP" && bash "$GATES" ) || err "the gates refused the gathered head $HEAD_SHA — see the rows above" "fix in $WTP, commit, then --continue $BATCH"
  printf 'gather: gates passed once on %s\n' "${HEAD_SHA:0:12}"
}
# An errand that already shipped by a squash is not an ancestor of the base, so --finished and
# the ancestor checks above still pick it, and the batch merges to the base's own tree. Such a
# batch would open an empty PR (#995); refuse it before the gates and again before the push.
refuse_empty() {
  git -C "$WTP" diff --quiet "$REMOTE/$BASE" HEAD -- 2>/dev/null || return 0
  err "the batch changes nothing against $REMOTE/$BASE: every errand in it already shipped (a squash hides it from git's ancestry)" \
      "nothing to ship — mark the errands shipped, remove the worktree $WTP, and keep or delete their branches by hand" 4
}
# A caller that PROVED one head (bin/forge/batch-delivery.sh: built and trialled it) ships that head or none.
expect_head() {
  [ -z "${GATHER_EXPECT_HEAD:-}" ] || [ "$(git -C "$WTP" rev-parse HEAD)" = "$GATHER_EXPECT_HEAD" ] \
    || err "the batch head is no longer the proven ${GATHER_EXPECT_HEAD:0:12} (the base or the batch moved)" "prove the new head first" 5
}
catch_up || true
refuse_empty
expect_head
run_gates
# Main may move WHILE the wards run. Catch up again before the push; a moved base means a new head,
# and a new head is gated again (its stamp is new). Twice at most — a base moving faster than the
# gate is a fault to name, not a loop to run.
tries=0
while [ "$NOPR" = 0 ]; do
  rc=0; catch_up || rc=$?
  [ "$rc" = 10 ] || break
  tries=$((tries + 1))
  [ "$tries" -le 2 ] || err "$REMOTE/$BASE moved three times while the batch was gated" "run --continue $BATCH when main is quieter"
  run_gates
done
printf 'gated=%s\n' "$HEAD_SHA" >>"$MANIFEST"
refuse_empty
expect_head

if [ "$NOPR" = 1 ]; then
  printf 'gather: gathered and gated on %s in %s — not pushed (--no-pr)\n' "$BRANCH" "$WTP"
  exit 0
fi
[ "$CANDIDATE" = 1 ] || { [ -n "$HOUSE" ] && [ -n "$FLEET" ]; } || err "the PR signature needs --house and --fleet" "pass them, or GATHER_HOUSE/GATHER_FLEET"
# rule 3: the hand must be the identity this machine names for this duty
warden_require_identity || err "the identity this machine names for gather does not answer (bin/forge/warden-lib.sh rule 3)"

# ── one push, one PR ────────────────────────────────────────────────────────
# The gates above ARE the pre-push hook's text, run once on this exact sha; the push
# skips the hook so the same suite does not run twice. Refuse if the head moved since.
[ "$(git -C "$WTP" rev-parse HEAD)" = "$HEAD_SHA" ] || err "the head moved after the gates ran" "--continue $BATCH to gate again"
git -C "$WTP" push -q --no-verify -u "$REMOTE" "$BRANCH" || err "push of $BRANCH failed"

# ── the candidate round (plan 434): pushed, no PR, this machine marked. No errand is "shipped" yet ──
if [ "$CANDIDATE" = 1 ]; then
  # an app's candidate is cut from the app clone; the marker names the app so each tick runs apps.sh update --ref
  APP=""
  if [ "$GATHER_REPO_NAME" != "$(warden_repo_of "$HERE_ROOT" 2>/dev/null)" ]; then
    APP="$(app_id_for_repo "$GATHER_REPO_NAME")"
    [ -n "$APP" ] || err "$GATHER_REPO_NAME is not an app repository in the app registry" "run from a clone of zerwiz/ymir or an app listed in config/app-repos.yaml"
  fi
  RC_DOOR="$WTP/bin/engine/runtime-candidate.sh"; [ -r "$RC_DOOR" ] || RC_DOOR="$HERE_ROOT/bin/engine/runtime-candidate.sh"
  CF_DOOR="$WTP/bin/engine/candidate-follow.sh"; [ -r "$CF_DOOR" ] || CF_DOOR="$HERE_ROOT/bin/engine/candidate-follow.sh"
  warden_runes gathered "pushed candidate $BRANCH to $GATHER_REPO_NAME, no pull request (RULES/59) — gates passed once on ${HEAD_SHA:0:12}" >/dev/null || true
  bash "$RC_DOOR" enrol "$BRANCH" --head "$HEAD_SHA" --from "$CUTTER" ${APP:+--app "$APP"} ${PLAN:+--plan "$PLAN"} \
    || printf 'warning: this machine was not marked — run: bin/engine/runtime-candidate.sh enrol %s --from %s %s\n' "$BRANCH" "$CUTTER" "${APP:+--app $APP }" >&2
  printf 'gather[1]{batch,candidate,head,app,pr}:\n  "%s","%s","%s","%s","none yet"\n' "$BATCH" "$BRANCH" "${HEAD_SHA:0:12}" "${APP:-core}"
  # step 7: cutting the candidate marks every other machine over its own road; each one's loop builds, flips,
  # updates the app (or touched apps) and checks, and answers by itself. A machine that cannot be marked is told
  # the by-hand line by its arm holder and paged if it stays silent.
  if [ -r "$CF_DOOR" ]; then
    bash "$CF_DOOR" enrol-fleet "$BRANCH" --head "$HEAD_SHA" ${APP:+--app "$APP"} ${PLAN:+--plan "$PLAN"} \
      || printf 'warning: the fleet was not marked — run: bin/engine/candidate-follow.sh enrol-fleet %s%s\n' "$BRANCH" "${APP:+ --app $APP}" >&2
  else
    printf 'help: each other machine runs: bash ~/ymir-runtime/bin/engine/runtime-candidate.sh enrol %s%s%s --from %s && bash ~/ymir-runtime/bin/engine/runtime-deploy.sh\n' "$BRANCH" "${APP:+ --app $APP}" "${PLAN:+ --plan $PLAN}" "$CUTTER"
  fi
  exit 0
fi

BODY="$(mktemp)"; trap 'rm -f "$BODY"' EXIT
{
  printf 'MERGE WITH A MERGE COMMIT — this is a gathered batch; a squash erases every errand'"'"'s history.\n\n'
  printf 'One batch, gathered by `bin/forge/gather.sh` (RULES/08, the batch road): every errand below\n'
  printf 'committed on its own branch and never pushed; the helm merged them in one worktree from\n'
  printf 'fresh `%s/%s` and the gates ran once on head `%s`.\n\n' "$REMOTE" "$BASE" "${HEAD_SHA:0:12}"
  printf '**Merge with a merge commit, not squash:** squashing erases each errand'"'"'s history and leaves git\n'
  printf 'thinking the branches are unmerged. `bin/forge/merge-method.sh` picks the flag for the tools.\n\n'
  printf '| Branch | Errand | Acclaim |\n|---|---|---|\n'
  grep -E '^merged=' "$MANIFEST" | while IFS=$'\t' read -r br id acc; do
    printf '| `%s` | %s | %s |\n' "${br#merged=}" "$id" "$(printf '%s' "$acc" | tr '|' '/')"
  done
} >"$BODY"
n="$(grep -c '^merged=' "$MANIFEST")"
PR_OPEN=bin/forge/pr-open.sh; [ -r "$WTP/$PR_OPEN" ] || PR_OPEN="$HERE_ROOT/$PR_OPEN"  # another repository ships no door: ours acts on its checkout
url="$(cd "$WTP" && PR_OPEN_DIR="$WTP" bash "$PR_OPEN" --role helm --house "$HOUSE" --fleet "$FLEET" --errand "$BATCH" \
  --authority "RULES/08 batch road; the Allfather merges" --proves "gates passed once on ${HEAD_SHA:0:12}" \
  --title "gather: $n errands in one batch ($BATCH)" --body-file "$BODY")"; open_rc=$?
# exit 4 is pr-open's read-back (plan 387): the PR stands, its body did not land as written — said, not fatal
if [ "$open_rc" = 4 ]; then
  printf 'gather: WARNING — %s opened, but its body on GitHub does not match what was sent; fix the body by hand\n' "$url" >&2
elif [ "$open_rc" != 0 ]; then
  err "the PR could not be opened (the branch is pushed)" "open it by hand from $WTP"
fi
case "$url" in
  https://*/pull/[0-9]*) ;;
  *) err "the PR opener printed no pull-request URL (got '${url:-nothing}') — nothing is marked shipped" "the branch is pushed; open the PR by hand from $WTP, then re-run" ;;
esac
printf 'pr=%s\n' "$url" >>"$MANIFEST"
# rule 4: every outward act is a Rune — what was pushed, where, as whom, and on what verdict.
warden_runes gathered "pushed $BRANCH ($n errand(s)) to $GATHER_REPO_NAME and opened $url — gates passed once on ${HEAD_SHA:0:12}" >/dev/null || true

# ── the record ──────────────────────────────────────────────────────────────
grep -E '^merged=' "$MANIFEST" | while IFS=$'\t' read -r br id acc; do
  [ "$id" = "-" ] && continue
  printf 'done: shipped in PR %s (batch %s)\n' "$url" "$BATCH" >>"$STATE/$id.status"
done
# The batch itself closes too, so its integration worktree is reaped once the branch is held
# on the remote (bin/forge/worktree-reap.py, plan 339.4). The branch is never deleted.
printf 'done: shipped %s errand(s) in PR %s\n' "$n" "$url" >>"$STATE/$BATCH.status"
if [ "${GATHER_SKIP_WELL:-0}" != 1 ] && [ -r "$MAIN_ROOT/bin/records/mimir.sh" ]; then
  bash "$MAIN_ROOT/bin/records/mimir.sh" observe \
    "Batch $BATCH gathered $n branches into one PR $url; gates ran once on ${HEAD_SHA:0:12}. Branches: $(grep -E '^merged=' "$MANIFEST" | cut -f1 | sed 's/^merged=//' | tr '\n' ' ')" \
    --source helm --task "$BATCH" --tags gather,batch,delivery >/dev/null 2>&1 \
    || printf 'warning: the well did not take the batch record\n' >&2
fi
printf 'gather[1]{batch,branches,head,pr}:\n  "%s","%s","%s","%s"\n' "$BATCH" "$n" "${HEAD_SHA:0:12}" "$url"
