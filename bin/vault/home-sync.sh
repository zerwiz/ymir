#!/usr/bin/env bash
# home-sync.sh — the one door for editing the home: pull first, ship right after (RULES/50).
#
# The home ($YMIR_HOME, a private git repo) is written by every seat in the fleet and by
# their crons. A seat that edits on a stale tree, or commits and leaves the commit local,
# is how 1,077 conflicts and three plan-number collisions happened in one hour on
# 2026-11-10. So every edit is a short window: BEGIN (fetch + merge origin) → edit →
# SHIP (commit named paths, merge origin again, push, retry on a lost race).
#
#   home-sync.sh begin                   # fetch + merge origin/main; refuse on a real conflict. Another
#                                        #   seat's uncommitted file in the way is NAMED, and begin goes on
#                                        #   with the tree behind: it never stashes or touches that file
#   home-sync.sh ship "<msg>" <path>…    # begin, stage NAMED paths, commit, push (retries)
#   home-sync.sh ship --dry-run "<msg>" <path>…   # show what would be staged; touch nothing
#   home-sync.sh status                  # ahead / behind / dirty, one TOON row
#   home-sync.sh push                    # push what is already committed (the heart's door); stages nothing
#   home-sync.sh setup                   # seat the merge drivers and the mail redaction filter
#   home-sync.sh filter-check <path>…    # does this seat redact every named path? (exit 1 when not)
#
# Laws carried here, each from an older rule:
#   - named paths only, never `git add -A` (Rule 04 staging discipline)
#   - never delete a tracked file (Rule 11) and never force-push (Rule 45)
#   - append-only records merge by UNION through .gitattributes (Rule 06) — never by hand
#   - a real conflict is refused with the names, never resolved silently
#   - only the named paths are committed, whatever another seat has staged; when their dirty files
#     keep this tree from merging, the merge and the push are made in a temporary clean worktree
#   - the home's writer lock (shared with the heart's door) is held for LOCAL work only — a merge, a commit —
#     and never across a fetch or a push, so a slow or absent GitHub cannot hold a seat's write (plan 126)
#   - the mail spine is REDACTED by a clean filter, and git config does not travel: `setup` seats
#     it and `ship` REFUSES the spine on a seat without it (plan 116 §18, RULES/24)
#
# THE HOME DOOR (plan 126, 2026-12-11): when the fleet registry says "home_door": true, a seat that is not
# the heart never commits or pushes. `begin` sends its journal and refreshes the backup, `ship` sends the
# named files to the heart (queued while the heart is down; exit 3 on a stale write), `status` shows the
# journal. bin/vault/home_door.py does it. On the heart nothing changes but one lock shared with the door.
#
# Env: YMIR_HOME (via hoard-lib) · HOME_SYNC_REMOTE (origin) · HOME_SYNC_BRANCH (main)
#      HOME_SYNC_TRIES (5) · YMIR_OFFLINE=1 (a stated skip of the fetch, Rule 25)
# Exit: 0 ok · 1 failed · 2 usage · 3 conflict refused (the tree is left as it was)

# card:
#   id: home-sync
#   does: edit the private home: pull first, then commit named paths and push
#   when: edit the home; ship a plan; commit private files
#   run: bin/vault/home-sync.sh ship "<msg>" <path>
#   effect: write, network
#   test: bin/vault/tests/test_home_redaction_filter.sh
# end card
set -uo pipefail

# A git hook exports GIT_DIR (and in a worktree, more): left set, every `git -C <home>` below would work on the
# calling repository with the home as its work tree (2026-12-10: a pre-push merged code into the home). Clear them.
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || true

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
REMOTE="${HOME_SYNC_REMOTE:-origin}"
BRANCH="${HOME_SYNC_BRANCH:-main}"
TRIES="${HOME_SYNC_TRIES:-5}"

usage() { sed -n '2,39p' "$0" | sed 's/^# \{0,1\}//'; }
case "${1-}" in "") usage >&2; exit 2 ;; -h|--help) usage; exit 0 ;; -v|--version) echo "$VERSION"; exit 0 ;; esac

hoard="$(bash "$ROOT/bin/vault/hodd.sh" path 2>/dev/null || true)"
[ -n "$hoard" ] || { echo "home-sync: no home (YMIR_HOME unresolved)" >&2; exit 1; }
HOME_DIR="$(dirname "$hoard")"
g() { git -C "$HOME_DIR" "$@"; }
g rev-parse --git-dir >/dev/null 2>&1 || { echo "home-sync: $HOME_DIR is not a git repo" >&2; exit 1; }
DOOR_PY="$SCRIPT_DIR/home_door.py"
home_door_mode() { [ -f "$DOOR_PY" ] && YMIR_HOME="$HOME_DIR" python3 "$DOOR_PY" mode 2>/dev/null || echo off; }

setup() {
  # `merge=ours` is not built in; it needs a driver per clone. union is built in.
  [ "$(g config --get merge.ours.driver 2>/dev/null)" = "true" ] || g config merge.ours.driver true
  seat_redaction
  # Seat the home's write guard (plan 442): a direct `git commit` in the home is refused; every write
  # goes through this door or the home door, and both stamp the commit.
  if [ -x "$ROOT/bin/gates/guards/hoard-guard.sh" ]; then
    YMIR_HOME="$HOME_DIR" bash "$ROOT/bin/gates/guards/hoard-guard.sh" --install >/dev/null 2>&1 || true
  fi
}

# ── the redaction filter is SEATED, not remembered (2026-11-20, plan 116 §18) ────────────────────
# The mail spine travels with the home (the Allfather, 2026-11-20), so a credential is kept out of
# git by a CLEAN FILTER: `.gitattributes` says `hodd/memory/mail/messages.jsonl filter=gna-redact`,
# and the filter is `hodd/bin/mail-redact.py`. Git config does NOT travel with a clone, so a seat
# that only pulled the home had the attribute, no filter, and would have committed RAW mail with
# passwords in it — the filter was seated by hand on one machine and nowhere else. It is seated
# here, in the same door that already seats the merge driver, and `ship` refuses the spine on a
# seat where it is not configured (check_filtered).
REDACT_NAME="gna-redact"
REDACT_SCRIPT="hodd/bin/mail-redact.py"
seat_redaction() {
  [ -f "$HOME_DIR/$REDACT_SCRIPT" ] || return 0
  local want="python3 $REDACT_SCRIPT"
  [ "$(g config --get "filter.$REDACT_NAME.clean" 2>/dev/null)" = "$want" ] \
    || g config "filter.$REDACT_NAME.clean" "$want"
  [ "$(g config --get "filter.$REDACT_NAME.smudge" 2>/dev/null)" = "cat" ] \
    || g config "filter.$REDACT_NAME.smudge" cat
  # `required` is the half that matters: without it git commits the file UNFILTERED when the
  # script fails, which is the accident this door exists to make impossible.
  [ "$(g config --get "filter.$REDACT_NAME.required" 2>/dev/null)" = "true" ] \
    || g config "filter.$REDACT_NAME.required" true
}

# check_filtered <path>… — print each named path this seat would commit UNREDACTED.
# The attribute is read from .gitattributes by git itself (`check-attr`), never from a list here,
# so a newly filtered path is covered the day its attribute is added.
check_filtered() {
  local p f
  for p in "$@"; do
    f="$(g check-attr filter -- "$p" 2>/dev/null | sed 's/.*: //')"
    case "$f" in ''|unspecified|unset) continue ;; esac
    if [ -z "$(g config --get "filter.$f.clean" 2>/dev/null)" ]; then
      printf '  %s — filter.%s.clean is not configured\n' "$p" "$f"; continue
    fi
    [ "$(g config --get "filter.$f.required" 2>/dev/null)" = true ] \
      || printf '  %s — filter.%s.required is not true (git would commit it unfiltered on a failure)\n' "$p" "$f"
  done
}

fetch() {
  if [ "${YMIR_OFFLINE:-0}" = 1 ]; then echo "home-sync: YMIR_OFFLINE=1 — base UNVERIFIED (skip fetch)" >&2; return 0; fi
  g fetch -q "$REMOTE" "$BRANCH" 2>/dev/null || { echo "home-sync: fetch failed — base UNVERIFIED" >&2; return 1; }
}

merge_origin() {
  # One merge, not a rebase: a rebase replays every local commit and can hit the same
  # append-only file N times; a merge resolves it once, and union attributes make most
  # of those resolutions automatic.
  local behind said; behind="$(g rev-list --count "HEAD..$REMOTE/$BRANCH" 2>/dev/null || echo 0)"
  [ "$behind" -gt 0 ] || return 0
  # A merge someone else has open is theirs: aborting it would throw their resolution away.
  if g rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
    echo "home-sync: a merge is already open in $HOME_DIR — refused, left as it is. Finish it (git commit) and retry." >&2
    return 3
  fi
  if ! said="$(LC_ALL=C git -C "$HOME_DIR" merge -q --no-edit "$REMOTE/$BRANCH" 2>&1)"; then
    local conflicted; conflicted="$(g diff --name-only --diff-filter=U 2>/dev/null)"
    if [ -n "$conflicted" ]; then
      g merge --abort >/dev/null 2>&1 || true
      printf 'home-sync[conflict]{file}:\n' >&2
      printf '%s\n' "$conflicted" | sed 's/^/  "/;s/$/"/' >&2
      printf 'home-sync: %s behind and the merge conflicts — refused, tree unchanged. Resolve by the conflict law (union append-only, regenerate generated, renumber numbers) and retry.\n' "$behind" >&2
      return 3
    fi
    g merge --abort >/dev/null 2>&1 || true
    case "$said" in
      *"would be overwritten by merge"*)
        # git refused before it changed anything: uncommitted work stands in the way
        printf 'home-sync[stale]{behind,why}:\n  %s,"uncommitted files stand in the way of the merge"\n' "$behind" >&2
        printf '%s\n' "$said" | sed -n 's/^\t/  in the way: /p' >&2
        return 4 ;;
    esac
    printf 'home-sync: merge of %s/%s failed:\n%s\n' "$REMOTE" "$BRANCH" "$said" >&2
    return 1
  fi
}

# begin_locked — the local half of begin (the drivers and the merge). Call it holding the lock; the fetch
# that must come before it is the caller's, and it is never made here.
begin_locked() {
  setup
  local rc=0; merge_origin || rc=$?
  [ "$rc" = 4 ] || return "$rc"
  echo "home-sync: begin goes on with the tree behind — read the newest copy with 'git show $REMOTE/$BRANCH:<path>'; ship merges your named paths in a clean worktree" >&2
  return 0
}

begin() {
  fetch || true        # network first, outside the lock
  lock_home
  local rc=0; begin_locked || rc=$?
  unlock_home
  return "$rc"
}

# push_clean — merge this seat's HEAD onto origin in a throwaway worktree and push that, leaving the
# home's working tree exactly as it was. For the tree another seat's dirty files keep from merging.
# 0 pushed · 1 lost the race or failed (retry) · 3 conflict refused
push_clean() {
  local tmp rc=0 conflicted
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/home-sync.XXXXXX")" || return 1
  if ! g worktree add -q --detach "$tmp/tree" "$REMOTE/$BRANCH" >/dev/null 2>&1; then rmdir "$tmp"; return 1; fi
  if git -C "$tmp/tree" merge -q --no-edit "$(g rev-parse HEAD)" >/dev/null 2>&1; then
    git -C "$tmp/tree" push -q "$REMOTE" "HEAD:$BRANCH" 2>/dev/null || rc=1
  else
    conflicted="$(git -C "$tmp/tree" diff --name-only --diff-filter=U 2>/dev/null)"
    if [ -n "$conflicted" ]; then
      printf 'home-sync[conflict]{file}:\n' >&2
      printf '%s\n' "$conflicted" | sed 's/^/  "/;s/$/"/' >&2
      rc=3
    else rc=1; fi
  fi
  g worktree remove --force "$tmp/tree" >/dev/null 2>&1   # clobber-ok: this function's own temporary worktree
  rmdir "$tmp" 2>/dev/null || true
  return "$rc"
}

status() {
  fetch >/dev/null 2>&1 || true
  local a b d
  a="$(g rev-list --count "$REMOTE/$BRANCH..HEAD" 2>/dev/null || echo '?')"
  b="$(g rev-list --count "HEAD..$REMOTE/$BRANCH" 2>/dev/null || echo '?')"
  d="$(g status --porcelain --untracked-files=no | wc -l | tr -d ' ')"
  printf 'home-sync[1]{home,ahead,behind,dirty_tracked}:\n  "%s",%s,%s,%s\n' "$HOME_DIR" "$a" "$b" "$d"
}

# one writer at a time with the heart's door, which takes this same lock.
#
# NETWORK I/O IS NEVER INSIDE IT (2026-12-11, the judge's item on pull request 1042): with an unreachable
# origin a fetch sat in this lock for 20.2 s, the door's own writes queued behind it, and the canary gave up
# with a BrokenPipeError in the door's log. So the lock is taken for LOCAL work only — the merge, the staging,
# the commit — and released before any fetch, push or retry sleep.
lock_home() {
  command -v flock >/dev/null 2>&1 || return 0
  exec 9>>"$(g rev-parse --absolute-git-dir)/ymir-home-door.lock"
  flock -w 600 9 || { echo "home-sync: the home stayed locked for 10 minutes — try again" >&2; exit 1; }
}

unlock_home() {
  command -v flock >/dev/null 2>&1 || return 0
  flock -u 9 2>/dev/null || true
}

# A shelf that is a symlink (the heart's hodd -> private-hodd) is named through git at its target:
# hodd/memory/x is tracked as private-hodd/memory/x. Every path-taking branch canonicalises its named
# paths through the same helper before checking, previewing or staging them.
canon_shelf() {  # <path> -> the tracked spelling of a symlinked shelf
  local p="${1-}"
  case "$p" in
    hodd|hodd/*) if [ -L "$HOME_DIR/hodd" ] && [ -d "$HOME_DIR/private-hodd" ]; then
                   p="private-hodd${p#hodd}"; p="${p%/}"
                 fi ;;
  esac
  printf '%s' "$p"
}
canon_args() {  # sets CANON_ARGS to <paths> canonicalised through canon_shelf
  local _p _out=()
  for _p in "$@"; do _out+=("$(canon_shelf "$_p")"); done
  CANON_ARGS=("${_out[@]}")
}

ship() {
  if [ "${1-}" = "--dry-run" ]; then
    shift; local m="${1:-}"; shift || true
    [ -n "$m" ] && [ $# -gt 0 ] || { echo 'usage: home-sync.sh ship --dry-run "<message>" <path> [path…]' >&2; exit 2; }
    canon_args "$@"; set -- "${CANON_ARGS[@]}"
    printf 'dry run — nothing staged, nothing committed, nothing pushed.\n  home: %s\n  message: %s\n  paths:\n' "$HOME_DIR" "$m"
    printf '    %s\n' "$@"
    printf '  what git would stage:\n'; g status --porcelain -- "$@" | sed 's/^/    /'
    local raw; raw="$(check_filtered "$@")"
    if [ -n "$raw" ]; then
      printf '  WARNING — a filtered path with no filter on this seat:\n%s\n' "$raw"
      printf '  a real ship would REFUSE (run home-sync.sh setup first)\n'
    fi
    return 0
  fi
  local msg="${1:-}"; shift || true
  [ -n "$msg" ] && [ $# -gt 0 ] || { echo 'usage: home-sync.sh ship "<message>" <path> [path…]' >&2; exit 2; }
  canon_args "$@"; set -- "${CANON_ARGS[@]}"
  local p
  for p in "$@"; do
    if [ ! -e "$HOME_DIR/$p" ] && g ls-files --error-unmatch -- "$p" >/dev/null 2>&1; then
      echo "home-sync: refusing to delete tracked $p (Rule 11 — retire by moving)" >&2; exit 1
    fi
  done
  # A FILTERED PATH ON A SEAT WITH NO FILTER IS RAW DATA IN GIT. Refuse before staging anything.
  local raw; raw="$(check_filtered "$@")"
  if [ -n "$raw" ]; then
    printf 'home-sync: refusing to stage a path this seat cannot redact — raw mail would travel:\n%s\n' "$raw" >&2
    printf 'help: run `home-sync.sh setup` (it seats filter.%s from %s), then ship again\n' "$REDACT_NAME" "$REDACT_SCRIPT" >&2
    exit 1
  fi
  fetch || true
  lock_home
  local rc=0
  begin_locked || rc=$?; [ "$rc" = 0 ] || { unlock_home; exit "$rc"; }
  # A TRACKED file under an ignored folder (the vault, hodd/secrets/platform.env.age) is added on purpose: it is
  # already in the home's history, and a sign-in that cannot ship it leaves a grant on one machine (2026-11-30).
  # An UNTRACKED ignored path is still refused — nothing new under an ignored folder enters the home by this door.
  local p
  for p in "$@"; do
    if g ls-files --error-unmatch -- "$p" >/dev/null 2>&1; then
      g add -f -- "$p" || { echo "home-sync: git add failed: $p" >&2; exit 1; }
    else
      g add -- "$p" || { echo "home-sync: git add failed: $p" >&2; exit 1; }
    fi
  done
  if g diff --cached --quiet -- "$@"; then echo "home-sync: nothing staged in the named paths"; else
    # `-- "$@"`: another seat's staged files stay staged and out of this commit
    g commit -q -m "$msg" -m "Home-Sync: $(hostname -s 2>/dev/null || echo seat)" -- "$@" \
      || { echo "home-sync: commit refused (a guard?) — see above" >&2; exit 1; }
  fi
  unlock_home          # the push is network: it never holds the door's writer
  push_loop "$@"
}

# push_loop [path…] — push what is committed; merge and retry on a lost race. It stages nothing.
push_loop() {
  local rc=0 i=1
  local clean=0 pushed
  while [ "$i" -le "$TRIES" ]; do
    pushed=0
    if [ "$clean" = 1 ]; then
      rc=0; push_clean || rc=$?
      case "$rc" in 0) pushed=1 ;; 3) echo "home-sync: the commit is local; resolve the conflict and ship again" >&2; exit 3 ;; esac
    elif g push -q "$REMOTE" "HEAD:$BRANCH" 2>/dev/null; then pushed=1
    fi
    if [ "$pushed" = 1 ]; then
      printf 'home-sync: shipped %s path(s) to %s/%s (try %s)\n' "$#" "$REMOTE" "$BRANCH" "$i"
      return 0
    fi
    # Lost the race: another seat pushed between our fetch and our push. Merge, retry.
    sleep "$(( (RANDOM % 3) + i ))"
    fetch || true          # network, then local: the lock is taken for the merge alone
    lock_home; rc=0; merge_origin || rc=$?; unlock_home
    case "$rc" in 0) clean=0 ;; 4) clean=1 ;; *) exit "$rc" ;; esac
    i=$((i+1))
  done
  echo "home-sync: push still rejected after $TRIES tries — the commit is local; run 'home-sync.sh ship' again" >&2
  exit 1
}

cmd="$1"; shift
if [ "$(home_door_mode)" = seat ]; then
  case "$cmd" in
    begin|status) setup; YMIR_HOME="$HOME_DIR" exec python3 "$DOOR_PY" "$cmd" ;;
    ship)
      if [ "${1-}" != "--dry-run" ]; then
        [ $# -ge 2 ] || { echo 'usage: home-sync.sh ship "<message>" <path> [path…]' >&2; exit 2; }
        setup
        YMIR_HOME="$HOME_DIR" python3 "$DOOR_PY" ship "$@" || exit $?
        exit 0
      fi ;;
  esac
fi
case "$cmd" in
  begin)  begin; exit $? ;;
  ship)   ship "$@" ;;
  push)   fetch || true; lock_home; rc=0; begin_locked || rc=$?; unlock_home
          [ "$rc" = 0 ] || exit "$rc"; push_loop ;;
  status) status ;;
  setup)  setup; echo "home-sync: merge.ours.driver and filter.$REDACT_NAME seated in $HOME_DIR" ;;
  filter-check)
    [ $# -gt 0 ] || { echo 'usage: home-sync.sh filter-check <path> [path…]' >&2; exit 2; }
    canon_args "$@"; set -- "${CANON_ARGS[@]}"
    raw="$(check_filtered "$@")"
    if [ -n "$raw" ]; then printf 'home-sync[unfiltered]{path}:' ; printf '\n'; printf '%s\n' "$raw"; exit 1; fi
    echo "home-sync: every named path is filtered on this seat" ;;
  *) echo "error: unknown action $cmd" >&2; usage >&2; exit 2 ;;
esac
