#!/usr/bin/env bash
# seat-currency.sh — is this seat's Ymir checkout, and its home, behind origin? Says so; changes nothing.
#
# WHY (plan 405, F11 — measured 2026-12-10): a seat's own checkout stood 2534 commits behind
# origin/main and its home 61 behind, and nothing said so. Every session started from old code and an
# old plan ledger, and a plan number was taken by hand that another seat already held (F13).
#
#   seat-currency.sh                 currency[2]{tree,path,state,detail} for the repo and the home
#   seat-currency.sh --head          only the trees that are BEHIND or DIVERGED, one loud line each
#                                    (silent when both are current) — what the Sága head prints
#   seat-currency.sh --repo <dir> --home <dir>   name the trees (default: this checkout's MAIN tree,
#                                    asked of git, and the home resolved by bin/vault/hoard-lib.sh)
#
# One bounded fetch per tree (YMIR_CURRENCY_FETCH_TIMEOUT, default 8 s); YMIR_OFFLINE=1 skips it and
# the verdict says "unverified". It never pulls, merges or resets: the remedy is printed, and a tree
# that is diverged or dirty is named as such, because a fast-forward cannot settle it.
# Exit: 0 every tree current (or unverified) · 1 a tree is behind or diverged · 2 usage.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO=""; HOME_TREE=""; HEAD_ONLY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2-}"; shift 2 ;;
    --home) HOME_TREE="${2-}"; shift 2 ;;
    --head) HEAD_ONLY=1; shift ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'error: unknown flag %s\nhelp: seat-currency.sh [--head] [--repo <dir>] [--home <dir>]\n' "$1" >&2; exit 2 ;;
  esac
done

if [ -z "$REPO" ]; then
  # the MAIN tree of the checkout this door lives in: a worktree's branch is not the seat's code
  _c="$(git -C "$SCRIPT_DIR" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  [ -n "$_c" ] && REPO="$(dirname "$_c")"
  unset _c
fi
if [ -z "$HOME_TREE" ]; then
  [ -r "$SCRIPT_DIR/../vault/hoard-lib.sh" ] && . "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null
  command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root HOME_TREE 2>/dev/null
fi
TIMEOUT="${YMIR_CURRENCY_FETCH_TIMEOUT:-8}"

verdict() {  # <dir> -> "state|detail"
  local d="$1" up behind ahead fetched="fetched" dirty=""
  [ -n "$d" ] && git -C "$d" rev-parse --git-dir >/dev/null 2>&1 || { printf 'absent|not a git tree'; return; }
  up="$(git -C "$d" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null)"
  [ -n "$up" ] || up="origin/main"
  if [ "${YMIR_OFFLINE:-0}" = 1 ]; then
    fetched="not fetched (YMIR_OFFLINE=1)"
  elif ! timeout "$TIMEOUT" git -C "$d" fetch --quiet "${up%%/*}" >/dev/null 2>&1; then
    fetched="not fetched (origin did not answer in ${TIMEOUT}s)"
  fi
  git -C "$d" rev-parse --verify -q "$up" >/dev/null 2>&1 || { printf 'unverified|%s is missing; %s' "$up" "$fetched"; return; }
  behind="$(git -C "$d" rev-list --count "HEAD..$up" 2>/dev/null || echo 0)"
  ahead="$(git -C "$d" rev-list --count "$up..HEAD" 2>/dev/null || echo 0)"
  [ -n "$(git -C "$d" status --porcelain --untracked-files=no 2>/dev/null | head -1)" ] && dirty=", tracked files changed"
  if [ "$behind" = 0 ]; then
    case "$fetched" in fetched) printf 'current|%s%s' "$up" "$dirty" ;; *) printf 'unverified|%s as last seen%s; %s' "$up" "$dirty" "$fetched" ;; esac
  elif [ "$ahead" = 0 ]; then
    printf 'behind|%s commit(s) behind %s%s%s — git -C "%s" pull --ff-only' "$behind" "$up" "$dirty" "$([ "$fetched" = fetched ] || printf ' (as last seen; %s)' "$fetched")" "$d"
  else
    printf 'diverged|%s commit(s) behind and %s ahead of %s%s — a fast-forward cannot settle it; the owner decides' "$behind" "$ahead" "$up" "$dirty"
  fi
}

rc=0; rows=""
for pair in "repo|$REPO" "home|$HOME_TREE"; do
  name="${pair%%|*}"; dir="${pair#*|}"
  v="$(verdict "$dir")"; state="${v%%|*}"; detail="${v#*|}"
  case "$state" in behind|diverged) rc=1 ;; esac
  if [ "$HEAD_ONLY" = 1 ]; then
    case "$state" in
      behind)   printf 'SEAT BEHIND: the %s is %s\n' "$name" "$detail" ;;
      diverged) printf 'SEAT BEHIND: the %s has diverged: %s\n' "$name" "$detail" ;;
    esac
  else
    rows="$rows  \"$name\",\"$dir\",\"$state\",\"$detail\"\n"
  fi
done
if [ "$HEAD_ONLY" = 0 ]; then
  printf 'currency[2]{tree,path,state,detail}:\n'; printf '%b' "$rows"
fi
exit "$rc"
