#!/usr/bin/env bash
# card:
#   id: branch-reap
#   does: remove merged clean worktrees and delete finished local and remote branches of one repository, recording every branch that has no copy on origin before it goes
#   when: too many branches; too many worktrees; clean up branches; delete merged branches; retire local-only branches; delete old branches
#   run: bin/forge/reap.sh <repo> --dry-run
#   effect: read, write, network
#   test: tests/test_reap.sh
#   reason: worktree-reap.py judges worktrees by errand status and never deletes a branch; housekeeping.sh keeps no record and never touches origin
# end card
# reap.sh — sweep one repository's finished worktrees and branches, and write down what cannot be got back.
#
#   reap.sh <repo> [--base <branch>] [--dry-run|--apply] [--record <dir>] [--keep <branch|glob>]
#
# --dry-run is the DEFAULT: one table of what would happen, nothing removed. --apply is the word that acts.
#
# THE BASE. Everything below is judged against ONE base: `--base <branch>` when named, else the
# repository's own `origin/HEAD`. There is NO main/master guess — a repository whose default is
# `preview` is read as preview, and one whose `origin/HEAD` cannot be resolved is refused and named
# (plan 403 §6.1). Setting it: `git -C <repo> remote set-head origin -a`.
#
# What it does:
#   worktree  removed when its branch is LANDED in the base AND its tree is clean. A dirty one is named
#             and left. The main checkout is never touched; neither is a detached or locked worktree,
#             nor one a live process stands in.
#   branch    (local) deleted when it is landed in the base, or when origin/<name> holds every one of
#             its commits. A branch that is checked out in a worktree that stays is never touched.
#   local-only branch (no origin/<name>, or commits origin/<name> does not hold): never deleted silently.
#             --apply writes one row per branch — name, commit, subject, date — into
#             <record>/<date>-<repo>.md BEFORE anything is deleted, and refuses the whole run when that
#             record cannot be written.
#   remote    branches landed in the base are deleted with `git push --no-verify` in batches: a ref
#             deletion is not a code push, and the pre-push gate judges the CURRENT branch. Each deletion
#             is pinned to the commit that was judged, so a branch that moved meanwhile is left alone.
#             An unlanded remote branch is never deleted.
#
# THE KEEP LIST. A long-lived branch is never swept, however merged it looks: a long-lived branch usually
# sits AT the base's tip, which is exactly what every merge test calls finished. `develop`, `staging`,
# `preview` and `release/*` are kept by default; `--keep <branch|glob>` adds one for the run, and
# $YMIR_HOME/config/reap-keep.txt adds them per repository, one per line as `<repo name or *> <pattern>`:
#
#     ymir release/*
#     * hotfix-*
#
# Both sweeps honour it — the local branch and the one on origin — and the table shows such a branch as
# `keep (long-lived)` instead of guessing it is spent. A pattern line that is not `<repo|*> <pattern>` is
# named in the output and ignored; a keep file that exists and cannot be read refuses the run.
#
# LANDED, not merely an ancestor: ancestry first, then patch identity (`git cherry` empty), which is what
# proves a SQUASH- or rebase-merged branch — this house merges by squash, and such a branch is no longer
# an ancestor of anything. The test lives in bin/forge/landed-lib.sh, shared with eindri-control.sh exit.
# Its limit is its own: a one-commit branch squashed onto the base is proven landed; a many-commit
# branch squashed into one is not.
#
# THE HONEST LIMIT: after `git gc --prune` the record is all that remains of a deleted local-only branch.
# Work worth keeping deserves a push, not a deletion.
#
# --apply refuses on a dirty main checkout, and when origin cannot be read. A dry run still answers there,
# and says that --apply would refuse.
#
# --base <branch>  the branch everything is judged against, `main` reading origin/main (default: origin/HEAD)
# --record <dir>   default $YMIR_HOME/hodd/data/retired-branches
# --keep <b|glob>  a long-lived branch that is never deleted; repeatable, on top of the defaults and the home's list
# Exit: 0 done · 1 refused, or a deletion failed · 2 usage.
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BATCH=40

# shellcheck source=/dev/null
. "$SCRIPT_DIR/landed-lib.sh" || { printf 'error: bin/forge/landed-lib.sh is missing — nothing can be called landed\n' >&2; exit 1; }

usage() { sed -n '/^# end card/,/^set -u/p' "${BASH_SOURCE[0]}" | sed '1d;$d' | sed 's/^# \{0,1\}//'; }
die() { printf 'error: %s\n' "$1" >&2; [ -z "${2-}" ] || printf 'help: %s\n' "$2" >&2; exit "${3:-1}"; }

REPO_ARG=""; APPLY=0; RECORD_DIR=""; BASE_ARG=""; KEEP_ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    --dry-run) APPLY=0 ;;
    --apply) APPLY=1 ;;
    --base) [ -n "${2-}" ] || die "--base needs a branch" "reap.sh <repo> --base origin/<branch>" 2; BASE_ARG="$2"; shift ;;
    --record) [ -n "${2-}" ] || die "--record needs a directory" "reap.sh <repo> --apply --record <dir>" 2; RECORD_DIR="$2"; shift ;;
    --keep) [ -n "${2-}" ] || die "--keep needs a branch or a glob" "reap.sh <repo> --keep 'release/*'" 2; KEEP_ARGS+=("$2"); shift ;;
    -*) die "unknown flag $1" "reap.sh <repo> [--base <branch>] [--dry-run|--apply] [--record <dir>] [--keep <b|glob>]" 2 ;;
    *) [ -z "$REPO_ARG" ] || die "one repository at a time" "reap.sh <repo>" 2; REPO_ARG="$1" ;;
  esac
  shift
done
[ -n "$REPO_ARG" ] || die "which repository?" "reap.sh <repo> [--base <branch>] [--dry-run|--apply] [--record <dir>] [--keep <b|glob>]" 2
git -C "$REPO_ARG" rev-parse --git-dir >/dev/null 2>&1 || die "$REPO_ARG is not a git repository" "" 2

# The main checkout is the first entry git lists, whichever worktree was named.
MAIN="$(git -C "$REPO_ARG" worktree list --porcelain | sed -n '1s/^worktree //p')"
[ -d "$MAIN" ] || die "cannot find the main checkout of $REPO_ARG"
g() { git -C "$MAIN" "$@"; }
NAME="$(basename "$MAIN" .git)"

# ── the keep list: a long-lived branch is never swept (plan 403 §6.4) ────────
# The default is the shape every repository's long-lived branches take; --keep and the home's list add to
# it. A long-lived branch sits AT the base's tip, so every merge test calls it spent — this is the one ward
# that answers "merged, and still not mine to delete".
KEEP=("develop" "staging" "preview" "release/*")
[ "${#KEEP_ARGS[@]}" = 0 ] || KEEP+=("${KEEP_ARGS[@]}")
keep_list() {  # read $YMIR_HOME/config/reap-keep.txt: `<repo name|*> <branch|glob>`, one per line
  local home="" file line n=0 scope pat rest
  if [ -n "${YMIR_HOME-}" ]; then home="$YMIR_HOME"
  elif . "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null && declare -F ymir_home_root >/dev/null 2>&1; then
    ymir_home_root home
  fi
  [ -n "$home" ] || return 0
  file="$home/config/reap-keep.txt"
  [ -e "$file" ] || return 0
  [ -r "$file" ] || die "refused: the keep list $file cannot be read — nothing was judged" "fix its permissions, or name the branch: reap.sh <repo> --keep <branch|glob>"
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    read -r scope pat rest <<<"$line"
    case "${scope-}" in ''|'#'*) continue ;; esac
    if [ -z "${pat-}" ]; then
      NOTES+=("$file line $n is not '<repo|*> <branch|glob>' — ignored, not guessed")
      continue
    fi
    case "$scope" in "$NAME"|'*') KEEP+=("$pat") ;; esac
  done <"$file"
}

# ── the facts, read once ─────────────────────────────────────────────────────
NOTES=()
ORIGIN_OK=1
# followRemoteHEAD=never: git 2.48+ re-creates a missing origin/HEAD on every fetch, which would turn "origin/HEAD
# cannot be resolved, so refuse" into a silent pick of whatever the remote says today. The base is the one the
# repository RECORDED (plan 403 §6.1); only `git remote set-head origin -a` may change it.
g -c remote.origin.followRemoteHEAD=never fetch --quiet origin >/dev/null 2>&1 || ORIGIN_OK=0
# What origin holds NOW. ls-remote, not the tracking refs: a fetch without --prune keeps ghosts, and a
# ghost would call a local branch "a duplicate" of a copy that no longer exists.
declare -A REMOTE=()
if [ "$ORIGIN_OK" = 1 ] && heads="$(g ls-remote --heads origin 2>/dev/null)"; then
  while read -r sha ref; do
    [ -n "$ref" ] && REMOTE["${ref#refs/heads/}"]="$sha"
  done <<<"$heads"
else
  ORIGIN_OK=0
  NOTES+=("origin cannot be read — remote branches are the last-fetched ones, and --apply would refuse")
  while read -r ref sha; do
    ref="${ref#refs/remotes/origin/}"; [ "$ref" = HEAD ] || REMOTE["$ref"]="$sha"
  done < <(g for-each-ref --format='%(refname) %(objectname)' refs/remotes/origin)
fi

# THE BASE: named, else this repository's own origin/HEAD — never a main/master guess (plan 403 §6.1).
if [ -n "$BASE_ARG" ]; then
  BASE="$(landed_base "$MAIN" "$BASE_ARG")" \
    || die "no $BASE_ARG in $MAIN — the base named cannot be read" "git -C $MAIN fetch origin, or reap.sh $MAIN --base origin/<branch>"
else
  BASE="$(landed_base "$MAIN")" \
    || die "cannot resolve origin/HEAD in $MAIN — the default branch is not guessed from main/master" "git -C $MAIN remote set-head origin -a, or name one: reap.sh $MAIN --base origin/<branch>"
fi
BASE_NAME="$(landed_name "$BASE")"            # origin/main
BASE_BRANCH="${BASE_NAME#origin/}"            # main

# LANDED — ancestry, else patch identity, so a SQUASH-merged branch counts (bin/forge/landed-lib.sh).
merged() { landed_in "$MAIN" "$BASE" "$1"; }
protected() { case "$1" in "$BASE_BRANCH"|main|master|HEAD) return 0 ;; esac; return 1; }
kept() {  # <branch> — long-lived: the shipped default, a --keep word, or the home's list
  local br=$1 p
  for p in "${KEEP[@]}"; do
    case "$br" in $p) return 0 ;; esac
  done
  return 1
}
keep_list

# .yggdrasil/ holds the worktrees themselves; a repo that forgot to ignore it is not "dirty" for that.
main_dirty="$(g status --porcelain 2>/dev/null | grep -v '^?? \.yggdrasil/' | grep -c .)"
[ "$main_dirty" = 0 ] || NOTES+=("the main checkout has $main_dirty uncommitted change(s) — --apply would refuse")

CWDS="$(for p in /proc/[0-9]*; do readlink "$p/cwd" 2>/dev/null; done | sort -u)"
occupied() {  # <path> — does a live process stand in it?
  local c
  while IFS= read -r c; do
    case "$c" in "$1"|"$1"/*) return 0 ;; esac
  done <<<"$CWDS"
  return 1
}

# ── the plan ─────────────────────────────────────────────────────────────────
ROWS=()                 # kind \t name \t commit \t action \t why
WT_REMOVE=()            # path
LOCAL_DELETE=()         # name \t sha
LOCAL_RECORD=()         # name \t sha \t state   (every deleted branch with no copy on origin)
REMOTE_DELETE=()        # name \t sha
declare -A HELD=()      # branches checked out in a worktree that STAYS
N_WT=0; N_LOCAL=0

row() { ROWS+=("$1"$'\t'"$2"$'\t'"${3:0:9}"$'\t'"$4"$'\t'"$5"); }

judge_worktree() {  # <path> <sha> <branch or ''> <locked> <prunable>
  local path=$1 sha=$2 br=$3 locked=$4 prunable=$5 why="" dirty
  [ -n "$path" ] || return 0
  if [ "$path" = "$MAIN" ]; then
    [ -z "$br" ] || HELD["$br"]=1
    return 0
  fi
  N_WT=$((N_WT + 1))
  if [ "$prunable" = 1 ] || [ ! -d "$path" ]; then why="its folder is gone (git worktree prune forgets it)"
  elif [ "$locked" = 1 ]; then why="locked"
  else
    if ! dirty="$(git -C "$path" status --porcelain 2>/dev/null)"; then why="git cannot read it"
    elif [ -n "$dirty" ]; then why="DIRTY: $(printf '%s\n' "$dirty" | grep -c .) uncommitted change(s)"
    elif occupied "$path"; then why="in use: a live process stands in it"
    elif [ -z "$br" ]; then why="detached HEAD, no branch to judge"
    elif ! merged "$sha"; then why="not merged into $BASE_NAME"
    fi
  fi
  if [ -z "$why" ]; then
    WT_REMOVE+=("$path")
    row worktree "$path" "$sha" remove "$br is merged and the tree is clean"
  else
    [ -z "$br" ] || HELD["$br"]=1
    row worktree "$path" "$sha" keep "${br:+$br — }$why"
  fi
}

w_path=""; w_sha=""; w_br=""; w_locked=0; w_prunable=0
while IFS= read -r line; do
  case "$line" in
    "worktree "*) w_path="${line#worktree }" ;;
    "HEAD "*) w_sha="${line#HEAD }" ;;
    "branch "*) w_br="${line#branch refs/heads/}" ;;
    locked*) w_locked=1 ;;
    prunable*) w_prunable=1 ;;
    "") judge_worktree "$w_path" "$w_sha" "$w_br" "$w_locked" "$w_prunable"
        w_path=""; w_sha=""; w_br=""; w_locked=0; w_prunable=0 ;;
  esac
done < <(g worktree list --porcelain; printf '\n')

while read -r br sha; do
  [ -n "$br" ] || continue
  N_LOCAL=$((N_LOCAL + 1))
  if protected "$br"; then continue; fi
  if kept "$br"; then row branch "$br" "$sha" keep "long-lived: the keep list names it"; continue; fi
  if [ -n "${HELD[$br]-}" ]; then row branch "$br" "$sha" keep "checked out in a worktree that stays"; continue; fi
  twin="${REMOTE[$br]-}"
  if [ -n "$twin" ] && g merge-base --is-ancestor "$sha" "$twin" 2>/dev/null; then
    LOCAL_DELETE+=("$br"$'\t'"$sha")
    row branch "$br" "$sha" delete "origin/$br holds every commit of it"
  elif merged "$sha"; then
    LOCAL_DELETE+=("$br"$'\t'"$sha")
    if [ -z "$twin" ]; then
      LOCAL_RECORD+=("$br"$'\t'"$sha"$'\t'"merged")
      row branch "$br" "$sha" record+delete "local-only, merged into $BASE_NAME"
    else
      row branch "$br" "$sha" delete "merged into $BASE_NAME"
    fi
  else
    LOCAL_DELETE+=("$br"$'\t'"$sha")
    LOCAL_RECORD+=("$br"$'\t'"$sha"$'\t'"UNMERGED")
    if [ -z "$twin" ]; then
      row branch "$br" "$sha" record+delete "local-only and unmerged: the only copy"
    else
      row branch "$br" "$sha" record+delete "unmerged, with commits origin/$br does not hold"
    fi
  fi
done < <(g for-each-ref --format='%(refname:lstrip=2) %(objectname)' refs/heads)

N_REMOTE=${#REMOTE[@]}
remote_unmerged=0
while IFS= read -r br; do
  [ -n "$br" ] || continue
  sha="${REMOTE[$br]}"
  protected "$br" && continue
  if kept "$br"; then row remote "$br" "$sha" keep "long-lived: the keep list names it"; continue; fi
  if ! merged "$sha"; then remote_unmerged=$((remote_unmerged + 1)); continue; fi
  if [ -n "${HELD[$br]-}" ]; then row remote "$br" "$sha" keep "merged, but checked out in a worktree that stays"; continue; fi
  REMOTE_DELETE+=("$br"$'\t'"$sha")
  row remote "$br" "$sha" delete "merged into $BASE_NAME"
done < <(printf '%s\n' "${!REMOTE[@]}" | LC_ALL=C sort)
[ "$remote_unmerged" = 0 ] || NOTES+=("$remote_unmerged unmerged remote branch(es) are left on origin, not listed")

# ── say it ───────────────────────────────────────────────────────────────────
q() { local s="${1//\"/\'}"; printf '"%s"' "$s"; }
printf 'reap[%s]{kind,name,commit,action,why}:\n' "${#ROWS[@]}"
for r in "${ROWS[@]}"; do
  IFS=$'\t' read -r kind name commit action why <<<"$r"
  printf '  %s,%s,%s,%s,%s\n' "$(q "$kind")" "$(q "$name")" "$(q "$commit")" "$(q "$action")" "$(q "$why")"
done
printf 'counts: repo=%s worktrees=%s local_branches=%s remote_branches=%s\n' "$NAME" "$N_WT" "$N_LOCAL" "$N_REMOTE"
printf 'plan: remove %s worktree(s) · delete %s local branch(es), %s of them recorded first · delete %s remote branch(es)\n' \
  "${#WT_REMOVE[@]}" "${#LOCAL_DELETE[@]}" "${#LOCAL_RECORD[@]}" "${#REMOTE_DELETE[@]}"
for n in "${NOTES[@]}"; do printf 'note: %s\n' "$n"; done

if [ "$APPLY" = 0 ]; then
  printf 'dry run: nothing was removed. reap.sh %s --apply does the rows above.\n' "$MAIN"
  exit 0
fi

# ── act ──────────────────────────────────────────────────────────────────────
[ "$main_dirty" = 0 ] || die "refused: the main checkout $MAIN is dirty — nothing was removed" "commit or discard its changes, then run again"
[ "$ORIGIN_OK" = 1 ] || die "refused: origin cannot be read — nothing was removed" "git -C $MAIN fetch origin"

# The record comes FIRST. If it cannot be written, nothing at all is deleted.
write_record() {
  local dir=$RECORD_DIR file entry br sha state subject when line home=""
  if [ -z "$dir" ]; then
    # shellcheck source=/dev/null
    . "$SCRIPT_DIR/../vault/hoard-lib.sh" || return 1
    ymir_home_root home
    [ -d "$home" ] || { printf 'error: no home at %s\n' "$home" >&2; return 1; }
    hoard_data_dir dir
    dir="$dir/retired-branches"
  fi
  mkdir -p "$dir" || return 1
  file="$dir/$(date +%Y-%m-%d)-$NAME.md"
  if [ ! -s "$file" ]; then
    {
      printf '# Retired branches — %s — %s\n\n' "$NAME" "$(date +%Y-%m-%d)"
      printf 'Branches `bin/forge/reap.sh --apply` deleted that had no full copy on origin. Append-only.\n\n'
      printf '**The honest limit:** after `git gc --prune` this record is all that remains. Work worth keeping\n'
      printf 'deserves a push, not a deletion. Until then, `git branch <name> <commit>` brings one back.\n\n'
      printf '| branch | commit | subject | commit date | state |\n|---|---|---|---|---|\n'
    } >"$file" || return 1
  fi
  for entry in "${LOCAL_RECORD[@]}"; do
    IFS=$'\t' read -r br sha state <<<"$entry"
    subject="$(g log -1 --format=%s "$sha")" || return 1
    when="$(g log -1 --format=%cs "$sha")" || return 1
    line="| \`${br//|/\\|}\` | $sha | ${subject//|/\\|} | $when | $state |"
    printf '%s\n' "$line" >>"$file" || return 1
    grep -qF -- "$sha" "$file" || return 1
  done
  RECORD_FILE="$file"
}

RECORD_FILE=""
if [ "${#LOCAL_RECORD[@]}" -gt 0 ]; then
  write_record || die "refused: the record of ${#LOCAL_RECORD[@]} local-only branch(es) cannot be written — nothing was removed" "reap.sh $MAIN --apply --record <a writable directory>"
  printf 'recorded: %s branch(es) in %s\n' "${#LOCAL_RECORD[@]}" "$RECORD_FILE"
fi

failed=0; wt_done=0; local_done=0; remote_done=0

CWDS="$(for p in /proc/[0-9]*; do readlink "$p/cwd" 2>/dev/null; done | sort -u)"
for path in "${WT_REMOVE[@]}"; do
  # asked again right before the act; `worktree remove` without --force refuses a tree that turned dirty
  if ! occupied "$path" && g worktree remove "$path" 2>/dev/null; then wt_done=$((wt_done + 1))
  else printf 'kept: worktree %s (it changed, or git refused)\n' "$path" >&2; failed=$((failed + 1)); fi
done
g worktree prune

for entry in "${LOCAL_DELETE[@]}"; do
  IFS=$'\t' read -r br sha <<<"$entry"
  if g worktree list --porcelain | grep -qxF "branch refs/heads/$br"; then
    printf 'kept: branch %s (checked out in a worktree)\n' "$br" >&2; failed=$((failed + 1))
  # update-ref deletes only if the branch still points at the commit that was judged and recorded
  elif g update-ref -d "refs/heads/$br" "$sha" 2>/dev/null; then
    g config --remove-section "branch.$br" 2>/dev/null
    local_done=$((local_done + 1))
  else
    printf 'kept: branch %s (it moved since it was judged)\n' "$br" >&2; failed=$((failed + 1))
  fi
done

push_delete() {  # <name\tsha>... — one push; each ref goes only if origin still has the judged commit
  local entry br sha leases=() specs=()
  for entry in "$@"; do
    IFS=$'\t' read -r br sha <<<"$entry"
    leases+=("--force-with-lease=refs/heads/$br:$sha")
    specs+=(":refs/heads/$br")
  done
  g push --quiet --no-verify "${leases[@]}" origin "${specs[@]}" >/dev/null 2>&1
}

i=0
while [ "$i" -lt "${#REMOTE_DELETE[@]}" ]; do
  batch=("${REMOTE_DELETE[@]:$i:$BATCH}")
  if push_delete "${batch[@]}"; then
    remote_done=$((remote_done + ${#batch[@]}))
  else
    # one refused ref must not hide which: retry this batch one at a time
    for entry in "${batch[@]}"; do
      if push_delete "$entry"; then remote_done=$((remote_done + 1))
      else printf 'kept: origin/%s (the remote refused, or it moved)\n' "${entry%%$'\t'*}" >&2; failed=$((failed + 1)); fi
    done
  fi
  i=$((i + BATCH))
done

printf 'reap-done[1]{worktrees_removed,local_deleted,remote_deleted,failed}:\n  %s,%s,%s,%s\n' \
  "$wt_done" "$local_done" "$remote_done" "$failed"
[ "$failed" = 0 ]
