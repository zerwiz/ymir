#!/usr/bin/env bash
# runtime-candidate.sh — the candidate marker: keeps this machine's pin on the RULES/59 candidate until it merges.
#
#   runtime-candidate.sh enrol <branch> [--plan N] [--pr N] [--by <who>] [--head <sha>] [--from <machine>] [--app <id>]
#   runtime-candidate.sh show                  the marker and the branch the pin follows
#   runtime-candidate.sh head                  one line for Saga's head; silent when there is no marker
#   runtime-candidate.sh sync [<checkout>]     ask origin: merged → cleared; gone → marked stale (Gróa runs this)
#   runtime-candidate.sh clear [--branch <b>]  remove the marker and the interim YMIR_RUNTIME_BRANCH lines
#   runtime-candidate.sh landed <branch> [--repo <owner/repo>]   the merge door: clear here, tell every arm holder
#   runtime-candidate.sh check                 page when the marker is older than 7 days or its branch is gone
#   runtime-candidate.sh set <key> <value>     the follower's own fields: applied tried tries rowsent (candidate-follow.sh)
#
# Env: YMIR_CANDIDATE_ME (the machine name, default the short hostname) · YMIR_RUNTIME_DIR (~/ymir-runtime) · YMIR_CANDIDATE_STALE_DAYS (7) · YMIR_CANDIDATE_ARM_SEND,
#      YMIR_APPS_HOME / YMIR_APP_REGISTRY (where an app candidate is installed and registered),
#      YMIR_CANDIDATE_NOTIFY (test seams; default bin/fleet/arm-send.sh and bin/notify/send.sh).
# Exit: 0 done · 1 a fault or a stale marker · 2 usage.

# card:
#   id: runtime-candidate
#   does: write, show and clear the marker that keeps a machine on the RULES/59 candidate release
#   when: enrol a machine in the candidate; which branch does the pin follow; clear the candidate after merge; stale candidate
#   run: bin/engine/runtime-candidate.sh show
#   effect: write, network
#   test: bin/engine/tests/test_runtime_candidate.sh
#   reason: release.sh builds one named ref and keeps nothing; nothing records which ref a machine must stay on
# end card
set -uo pipefail
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$HERE/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
. "$HERE/candidate-lib.sh"
home=""
declare -f ymir_home_root >/dev/null 2>&1 && ymir_home_root home 2>/dev/null
[ -n "$home" ] || home="${YMIR_HOME:-}"
conf="${home:+$home/config/runtime.env}"
[ -n "$conf" ] && [ -r "$conf" ] && . "$conf"
PIN="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
STATE=""; candidate_state_dir STATE
[ -n "$STATE" ] || { printf 'error: no home, so no state to keep the marker in\n' >&2; exit 1; }
MARK="$STATE/runtime-candidate"; CLEARED="$STATE/runtime-candidate.cleared"
ENVD="${XDG_CONFIG_HOME:-$HOME/.config}/environment.d"
STALE_DAYS="${YMIR_CANDIDATE_STALE_DAYS:-7}"
ME="${YMIR_CANDIDATE_ME:-$(hostname -s 2>/dev/null | tr "A-Z" "a-z")}"
now() { date -u +%FT%TZ; }
die() { printf 'error: %s\n' "$1" >&2; exit "${2:-1}"; }

write_mark() {  # stdin: the marker's lines — written beside, then renamed over
  local tmp
  mkdir -p "$STATE" && tmp="$(mktemp "$MARK.XXXXXX")" && cat >"$tmp" && mv -f "$tmp" "$MARK"
}
set_field() {  # <key> <value|""> — empty removes the line
  [ -r "$MARK" ] || return 0
  { grep -v "^$1=" "$MARK"; [ -z "$2" ] || printf '%s=%s\n' "$1" "$2"; } | write_mark
}
forget_cleared() {
  [ -r "$CLEARED" ] || return 0
  awk -F'\t' -v b="$1" '$1 != b' "$CLEARED" >"$CLEARED.tmp" && mv -f "$CLEARED.tmp" "$CLEARED"
}
repo_of() { git -C "$1" remote get-url origin 2>/dev/null | sed -e 's/\.git$//' -e 's#.*[:/]\([^/]*/[^/]*\)$#\1#'; }

app_field() {  # <app> <key> — one value from the app registry (repo -> owner/repo, home, default_branch)
  local reg="${YMIR_APP_REGISTRY:-$ROOT/config/app-repos.yaml}"
  [ -r "$reg" ] || reg="$ROOT/.agents/config/app-repos.yaml"
  [ -r "$reg" ] || return 1
  python3 - "$reg" "$1" "$2" <<'PY' 2>/dev/null
import re, sys
reg, want, key = sys.argv[1:]
cur = None
for line in open(reg):
    if line.startswith("- id:"):
        cur = line.split(":", 1)[1].strip()
    elif cur == want and re.match(r"^  [a-z_]+:", line):
        k, v = line.strip().split(":", 1)
        v = re.sub(r"\s+#.*$", "", v).strip()
        if k == "git":
            g = dict(re.findall(r"([a-z_]+):\s*([^,}\s]+)", v))
            if key == "repo":
                if g.get("owner") and g.get("repo"):
                    print(f"{g.get('owner')}/{g.get('repo')}")
                break
            if key in g:
                print(g[key])
                break
        elif k == key and key != "repo":
            # top-level `repo:` is the app's folder in Ymir's tree (apps/<dir>), never its owner/repo identity
            print(v)
            break
PY
}
app_repo_dir() {  # <app> — the installed app's clone path
  local home=""; home="$(app_field "$1" home || true)"; [ -n "$home" ] || home="$1"
  printf '%s' "${YMIR_APPS_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/ymir-apps}/$home/repo"
}

enrol() {
  local branch="${1:-}" plan="" pr="" by="" head="" from="" app="" rc=0 repo="" afetch=""
  [ -n "$branch" ] || die "enrol needs a branch" 2
  shift
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$1 needs a value" 2
    case "$1" in --plan) plan="$2" ;; --pr) pr="$2" ;; --by) by="$2" ;; --head) head="$2" ;; --from) from="$2" ;; --app) app="$2" ;; *) die "unknown flag $1" 2 ;; esac
    shift 2
  done
  [ "$branch" != main ] || die "main is not a candidate" 2
  git check-ref-format --branch "$branch" >/dev/null 2>&1 || die "not a branch name: $branch" 2
  if [ -n "$app" ]; then
    repo="$(app_field "$app" repo || true)"
    [ -n "$repo" ] || die "app $app is not in the app registry"
    afetch="$(app_repo_dir "$app")"
    if [ -d "$afetch/.git" ]; then
      candidate_on_origin "$afetch" "$branch" || rc=$?
      case "$rc" in
        0) git -C "$afetch" fetch -q origin "+refs/heads/$branch:refs/remotes/origin/$branch" \
             || die "could not fetch $branch from $repo"
           [ -n "$head" ] || head="$(git -C "$afetch" rev-parse "origin/$branch")" ;;
        2) [ -n "$head" ] || die "origin has no branch $branch — push the candidate first" ;;
        *) die "origin did not answer — nothing was written" ;;
      esac
    elif [ -z "$head" ]; then
      die "app $app is not cloned on this machine and no --head was given"
    fi
    [ -n "$head" ] || die "no head for app candidate $branch"
  else
    [ -d "$PIN/.git" ] || die "no pinned checkout at $PIN"
    candidate_on_origin "$PIN" "$branch" || rc=$?
    case "$rc" in 0) ;; 2) die "origin has no branch $branch — push the candidate first" ;; *) die "origin did not answer — nothing was written" ;; esac
    git -C "$PIN" fetch -q origin "+refs/heads/$branch:refs/remotes/origin/$branch" "+refs/heads/main:refs/remotes/origin/main" \
      || die "could not fetch $branch and main"
    [ -n "$head" ] || head="$(git -C "$PIN" rev-parse "origin/$branch")"
    git -C "$PIN" merge-base --is-ancestor "origin/$branch" origin/main && die "$branch holds nothing that main lacks — nothing to enrol"
    repo="$(repo_of "$PIN")"
  fi
  [ -n "$by" ] || by="$(sed -n 's/^primary=//p' "$HOME/.pi/agent/extensions/.ymir-seat" 2>/dev/null | head -1)"
  [ -n "$from" ] || from="$ME"
  printf 'branch=%s\nhead=%s\nby=%s\nat=%s\nplan=%s\npr=%s\nrepo=%s\nfrom=%s\napp=%s\n' \
    "$branch" "$head" "${by:-$ME}" "$(now)" "$plan" "$pr" "$repo" "$from" "$app" | write_mark || die "could not write $MARK"
  forget_cleared "$branch"
  printf 'enrolled\t%s\t%s\t%s\n' "$branch" "${head:0:12}" "$MARK"
}

strip_env_lines() {  # <branch> — the interim environment.d lines naming exactly this branch
  local f
  for f in "$ENVD"/*.conf; do
    [ -f "$f" ] || continue
    awk -v b="$1" '{ l = $0; sub(/^[ \t]*(export[ \t]+)?/, "", l); gsub(/["\047]/, "", l); sub(/[ \t]+$/, "", l) }
                   l == "YMIR_RUNTIME_BRANCH=" b { found = 1; next } { print }
                   END { exit !found }' "$f" >"$f.tmp" && { cat "$f.tmp" >"$f"; printf 'removed\t%s\tthe interim YMIR_RUNTIME_BRANCH=%s line\n' "$f" "$1"; }
    rm -f "$f.tmp"
  done
  if command -v systemctl >/dev/null 2>&1 \
     && systemctl --user show-environment 2>/dev/null | grep -qxF "YMIR_RUNTIME_BRANCH=$1"; then
    systemctl --user unset-environment YMIR_RUNTIME_BRANCH >/dev/null 2>&1 || true
  fi
}

clear_mark() {  # [<branch>] [<why>]
  local branch="${1:-}" why="${2:-cleared by hand}" marked=""
  candidate_field marked branch
  [ -n "$branch" ] || branch="$marked"
  [ -n "$branch" ] && [ "$branch" != main ] || { printf 'clear\tno candidate marker on this machine\n'; return 0; }
  local _app=""; candidate_field _app app
  [ "$marked" != "$branch" ] || rm -f "$MARK"
  forget_cleared "$branch"
  mkdir -p "$STATE" && printf '%s\t%s\t%s\n' "$branch" "$(now)" "$why" >>"$CLEARED"
  [ -n "$_app" ] || strip_env_lines "$branch"
  printf 'cleared\t%s\t%s\n' "$branch" "$why"
}

stale_reason() {  # prints why the marker is stale; 1 when it is not
  local branch="" gone="" at="" born
  candidate_field branch branch; [ -n "$branch" ] || return 1
  candidate_field gone gone
  [ -z "$gone" ] || { printf 'its branch %s is gone from origin' "$branch"; return 0; }
  candidate_field at at
  born="$(date -u -d "$at" +%s 2>/dev/null || date -j -u -f %FT%TZ "$at" +%s 2>/dev/null)" || return 1
  [ $(( $(date -u +%s) - born )) -gt $(( STALE_DAYS * 86400 )) ] || return 1
  printf '%s has been the candidate since %s, over %s days' "$branch" "$at" "$STALE_DAYS"
}

check() {
  local why send="${YMIR_CANDIDATE_NOTIFY:-$ROOT/bin/notify/send.sh}" msg
  why="$(stale_reason)" || { printf 'candidate\tok\tno stale marker\n'; return 0; }
  msg="stale candidate marker on $ME: $why — clear it: bin/engine/runtime-candidate.sh clear"
  printf 'STALE\t%s\n' "$msg"
  if [ -f "$send" ]; then
    local tier=()
    grep -q -- '--tier)' "$send" && tier=(--tier page)
    bash "$send" --source runtime-candidate --severity HIGH --key runtime-candidate-stale \
      --message "$msg" ${tier[@]+"${tier[@]}"} >/dev/null 2>&1 || true
  fi
  return 1
}

sync_mark() {  # <checkout> — the authoritative reading; offline changes nothing
  local dir="${1:-$PIN}" branch="" head="" rc=0 main_ref=refs/remotes/origin/main tip="" app=""
  candidate_field branch branch
  [ -n "$branch" ] && [ -d "$dir/.git" ] || return 0
  candidate_field app app
  if [ -n "$app" ]; then
    local aclone=""; aclone="$(app_repo_dir "$app")"
    [ -d "$aclone/.git" ] || return 0
    dir="$aclone"
  fi
  candidate_field head head
  candidate_on_origin "$dir" "$branch" || rc=$?
  case "$rc" in 0|2) ;; *) printf 'candidate\tkept\torigin did not answer\n'; return 0 ;; esac
  git -C "$dir" fetch -q origin "+refs/heads/main:$main_ref" 2>/dev/null || return 0
  if [ "$rc" = 0 ]; then
    git -C "$dir" fetch -q origin "+refs/heads/$branch:refs/remotes/origin/$branch" 2>/dev/null || return 0
    tip="$(git -C "$dir" rev-parse "refs/remotes/origin/$branch")"
    if git -C "$dir" merge-base --is-ancestor "$tip" "$main_ref"; then clear_mark "$branch" "merged into main"; return 0; fi
    set_field head "$tip"; set_field gone ""
  else
    if [ -n "$head" ] && git -C "$dir" merge-base --is-ancestor "$head" "$main_ref" 2>/dev/null; then
      clear_mark "$branch" "merged into main, branch deleted"; return 0
    fi
    set_field gone "$(now)"
    printf 'candidate\tstale\t%s is gone from origin — the pin follows %s\n' "$branch" "main or YMIR_RUNTIME_BRANCH"
  fi
}

landed() {  # <branch> [--repo r] — only a branch this machine knows as its candidate does anything
  local branch="${1:-}" repo="" marked="" mrepo="" conf_b="" send h
  [ -n "$branch" ] || die "landed needs a branch" 2
  [ "${2:-}" = --repo ] && repo="${3:-}"
  candidate_field marked branch
  candidate_field mrepo repo
  candidate_configured conf_b
  [ "$branch" != main ] && { [ "$marked" = "$branch" ] || [ "$conf_b" = "$branch" ]; } || return 0
  [ -z "$repo" ] || [ -z "$mrepo" ] || [ "$repo" = "$mrepo" ] || return 0
  clear_mark "$branch" "merged into main"
  send="${YMIR_CANDIDATE_ARM_SEND:-$ROOT/bin/fleet/arm-send.sh}"
  local line="candidate $branch merged — clear this machine's marker: bash ~/ymir-runtime/bin/engine/runtime-candidate.sh clear --branch $branch"
  for h in $(python3 -c 'import json,sys
print(" ".join(json.load(open(sys.argv[1])).get("hosts") or {}))' "${YMIR_FLEET_REGISTRY:-$home/hodd/data/fleet.json}" 2>/dev/null); do
    [ "$(printf '%s' "$h" | tr 'A-Z' 'a-z')" != "$ME" ] || continue
    if timeout 200 bash "$send" "$h" "$line" >/dev/null 2>&1; then printf 'told\t%s\n' "$h"
    else printf 'not-told\t%s\tits next Gróa run clears it\n' "$h"; fi
  done
}

case "${1:-show}" in
  enrol) shift; enrol "$@" ;;
  show)
    b=""; w=""; candidate_branch b; candidate_words w "$b"
    app=""; candidate_field app app
    if [ -n "$app" ]; then
      mb=""; candidate_field mb branch
      printf 'pin follows\t%s\t%s\n' "$b" "$w"
      printf 'app candidate\t%s\t%s\n' "$app" "$mb"
    else
      printf 'pin follows\t%s\t%s\n' "$b" "$w"
    fi
    [ ! -r "$MARK" ] || cat "$MARK" ;;
  branch) b=""; candidate_branch b; printf '%s\n' "$b" ;;
  head)
    b=""; candidate_field b branch; [ -n "$b" ] || exit 0
    at=""; plan=""; app=""; candidate_field at at; candidate_field plan plan; candidate_field app app
    s="$(stale_reason)" || s=""
    f="$(bash "$HERE/candidate-follow.sh" summary 2>/dev/null)"
    printf 'candidate: on %scandidate %s since %s%s%s%s\n' "${app:+app $app }" "$b" "$at" "${plan:+ (plan $plan)}" "${f:+ · $f}" "${s:+ · STALE: $s — bin/engine/runtime-candidate.sh clear}" ;;
  sync) sync_mark "${2:-}" ;;
  clear)
    b=""
    if [ "${2:-}" = --branch ]; then b="${3:-}"; [ -n "$b" ] || die "--branch needs a value" 2; fi
    clear_mark "$b" ;;
  landed) shift; landed "$@" ;;
  check) check ;;
  set)
    case "${2:-}" in applied|tried|tries|rowsent) ;; *) die "set takes applied|tried|tries|rowsent" 2 ;; esac
    [ -r "$MARK" ] || die "no candidate marker on this machine" 
    set_field "$2" "${3:-}" ;;
  -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown action $1 (enrol|show|head|sync|clear|landed|check|set)" 2 ;;
esac
