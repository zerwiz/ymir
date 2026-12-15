#!/usr/bin/env bash
# card:
#   id: delivery-mode
#   does: read an errand's delivery mode (report|branch|push|merge) and refuse a push or PR the mode forbids
#   when: worker push; gh pr create; report-only errand; remote owner registry check
#   run: bin/agents/delivery-mode.sh get
#   effect: read
#   test: bin/agents/tests/test_delivery_mode.sh
#   reason: a brief's delivery mode was never read by anything that ships, and report-only workers pushed and opened PRs
# end card
# delivery-mode.sh — the one reader of an errand's delivery mode, and the refusal every shipping door asks (plan 441).
#
# A brief's delivery mode is written into the errand record by the dispatcher as
# `delivery=report|branch|push|merge`. The pre-push hook, the smith's git and gh shims read it here:
#   report  a written report only: no push, no pull request
#   branch  commit on its own branch only: push allowed, pull request refused
#   push    push its branch and open its pull request, never merge raw
#   merge   push, open its pull request and may merge it through the author's own door (pr-seal.sh own)
# The outward remote must also be one the operator's project registry claims (bin/forge/warden-policy.py owns).
#
#   delivery-mode.sh id
#   delivery-mode.sh canonical <raw>
#   delivery-mode.sh infer <file|->
#   delivery-mode.sh get [--id ID]
#   delivery-mode.sh allow push|pr|merge-own [--id ID]
#   delivery-mode.sh owner <owner/repo|url>
#   delivery-mode.sh check-push <remote> [refspec...]
#   delivery-mode.sh check-push-hook <remote> [remote-url]
#   delivery-mode.sh check-pr [args...]
#
# Exit: 0 allowed · 1 refused (reason on stderr) · 2 usage.
set -u
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SELF_DIR/../.." && pwd)"
[ -r "$ROOT/bin/vault/hoard-lib.sh" ] && . "$ROOT/bin/vault/hoard-lib.sh"
YMIR_HOME="${YMIR_HOME:-}"
if [ -z "$YMIR_HOME" ] && declare -f ymir_home_root >/dev/null 2>&1; then ymir_home_root YMIR_HOME 2>/dev/null || true; fi
if [ -z "$YMIR_HOME" ] && declare -f hoard_root >/dev/null 2>&1; then
  _hr="$(hoard_root 2>/dev/null || true)"; [ -n "$_hr" ] && YMIR_HOME="$(dirname "$_hr")"
fi

canonical() {
  case "${1:-}" in
    report|report-only|scout|review|recon) printf 'report' ;;
    branch|local-only|localonly|batch) printf 'branch' ;;
    push|direct-PR|direct-pr|direct_pr|no-mistakes) printf 'push' ;;
    merge|pr-merge|author-merge) printf 'merge' ;;
    *) printf '' ;;
  esac
}

errand_id() {
  local id="" p
  if [ -n "${YMIR_ERRAND_ID:-}" ]; then id="$YMIR_ERRAND_ID"
  elif [ -n "${YMIR_SMITH:-}" ] && [ "$YMIR_SMITH" != direct ]; then id="$YMIR_SMITH"
  else
    p="${PWD:-}"
    case "$p" in */.yggdrasil/*) id="${p##*/.yggdrasil/}"; id="${id%%/*}" ;; esac
    if [ -z "$id" ]; then
      p="${BROKK_STATE_OVERRIDE:-${BROKK_MACHINE_STATE_DIR:-}}"
      case "$p" in */ymir/seats/*) id="${p##*/ymir/seats/}"; id="${id%%/*}" ;; esac
    fi
  fi
  printf '%s' "$id"
}

infer_text() {
  local src="${1:-}" text m
  if [ "$src" = "-" ] || [ -z "$src" ]; then text="$(cat)"
  elif [ -r "$src" ]; then text="$(cat "$src")"
  else return 0; fi
  m="$(printf '%s\n' "$text" | sed -n 's/^Delivery contract: mode=\([A-Za-z0-9_-]*\).*/\1/p' | head -1)"
  if [ -n "$m" ]; then canonical "$m"; return 0; fi
  # Judge the errand's own task words, never the fixed core's laws quoted above or below them.
  local task_text
  task_text="$(printf '%s\n' "$text" | awk '
    BEGIN { in_task=0; found=0 }
    /^# Task[[:space:]]*$/ { in_task=1; found=1; next }
    in_task && /^# / { exit }
    in_task { print }
    END { }')"
  [ -n "$task_text" ] && text="$task_text"
  # A brief's explicit words, when it carries no scaffolded contract line.
  if printf '%s\n' "$text" | grep -qiE 'REPORT ONLY|report-only|push nothing|no push at all|never push anything|never push to any (remote|branch)|do not push anything|don.t push anything|no branch, no push|no commit, no push'; then
    printf 'report'; return 0
  fi
  if printf '%s\n' "$text" | grep -qiE 'push and merge|may merge its own|merge your own clean|pr-seal\.sh own'; then
    if ! printf '%s\n' "$text" | grep -qiE 'never merge|do not merge|don.t merge'; then
      printf 'merge'; return 0
    fi
  fi
  if printf '%s\n' "$text" | grep -qiE 'do not open a (pr|pull request)|do NOT open a PR|never open a (pr|pull request)|without opening a (pr|pull request)|branch only|branch-only|commit only on|commit only to|no pull request|no PR'; then
    printf 'branch'; return 0
  fi
  if printf '%s\n' "$text" | grep -qiE 'open (a |the )?(pr|pull request)|gh pr create|push and open|push the branch and open'; then
    printf 'push'; return 0
  fi
  if printf '%s\n' "$text" | grep -qiE 'push your branch|commit and PUSH your branch|push your own branch|push the branch'; then
    printf 'branch'; return 0
  fi
  return 0
}

meta_file() {  # <id> -> path to an existing meta, or nothing
  local id="$1" d
  for d in "${YMIR_STATE_DIR:-}" "${BROKK_STATE_OVERRIDE:-}" "${BROKK_MACHINE_STATE_DIR:-}"; do
    [ -n "$d" ] && [ -r "$d/$id.meta" ] && { printf '%s' "$d/$id.meta"; return 0; }
  done
  if declare -f hoard_state_dir >/dev/null 2>&1; then
    d=""; hoard_state_dir d 2>/dev/null || true
    [ -n "$d" ] && [ -r "$d/$id.meta" ] && { printf '%s' "$d/$id.meta"; return 0; }
  fi
  for d in "${YMIR_HOME:-}/state" "$ROOT/state"; do
    [ -n "$d" ] && [ -r "$d/$id.meta" ] && { printf '%s' "$d/$id.meta"; return 0; }
  done
  return 0
}

brief_file() {  # <id> [meta] -> path to an existing brief, or nothing
  local id="$1" meta="${2:-}" b d
  if [ -n "$meta" ]; then
    b="$(sed -n 's/^brief=//p' "$meta" | tail -1)"
    [ -n "$b" ] && [ -r "$b" ] && { printf '%s' "$b"; return 0; }
  fi
  local data=""
  if declare -f hoard_data_dir >/dev/null 2>&1; then hoard_data_dir data 2>/dev/null || true; fi
  for b in \
    "${YMIR_DATA_DIR:-}/$id/brief.md" \
    "$data/$id/brief.md" \
    "${YMIR_HOME:-}/hodd/data/$id/brief.md" \
    "${YMIR_STATE_DIR:-}/eindri-briefs/$id.md" \
    "${YMIR_HOME:-}/state/eindri-briefs/$id.md"; do
    [ -n "$b" ] && [ -r "$b" ] && { printf '%s' "$b"; return 0; }
  done
  if declare -f hoard_state_dir >/dev/null 2>&1; then
    d=""; hoard_state_dir d 2>/dev/null || true
    [ -n "$d" ] && [ -r "$d/eindri-briefs/$id.md" ] && { printf '%s' "$d/eindri-briefs/$id.md"; return 0; }
  fi
  return 0
}

get_mode() {  # [id] -> canonical mode, or empty when this is not a worker errand
  local id="${1:-}" meta="" delivery="" legacy="" b="" m=""
  if [ -n "${YMIR_DELIVERY_MODE:-}" ]; then canonical "$YMIR_DELIVERY_MODE"; return 0; fi
  [ -n "$id" ] || id="$(errand_id)"
  if [ -n "$id" ]; then
    meta="$(meta_file "$id")"
    if [ -n "$meta" ]; then
      delivery="$(sed -n 's/^delivery=//p' "$meta" | tail -1)"
      [ -n "$delivery" ] || delivery="$(sed -n 's/^delivery_mode=//p' "$meta" | tail -1)"
      legacy="$(sed -n 's/^mode=//p' "$meta" | tail -1)"
      [ -n "$legacy" ] || legacy="$(sed -n 's/^kind=//p' "$meta" | tail -1)"
      if [ -n "$delivery" ]; then canonical "$delivery"; return 0; fi
      if [ -n "$legacy" ]; then
        m="$(canonical "$legacy")"
        [ -n "$m" ] && { printf '%s' "$m"; return 0; }
      fi
    fi
    b="$(brief_file "$id" "$meta")"
    if [ -n "$b" ]; then
      m="$(infer_text "$b")"
      [ -n "$m" ] && { printf '%s' "$m"; return 0; }
    fi
  fi
  case "${YMIR_SMITH_PR:-}" in direct) printf 'push'; return 0 ;; esac
  # An old seat with a record but no mode still behaves as before: branch push allowed, PR refused.
  if [ -n "$id" ]; then printf 'branch'; return 0; fi
  printf ''
}

refuse() { printf 'delivery-mode: refused: %s\n' "$*" >&2; exit 1; }

slug_of_url() {  # <url-or-slug> -> owner/repo, or LOCAL for a filesystem remote
  local u="${1:-}"
  u="${u%/}"; u="${u%.git}"
  case "$u" in
    "") return 0 ;;
    file://*|/*|./*|../*|.) printf 'LOCAL'; return 0 ;;
    *://*)
      local rest="${u#*://}"; rest="${rest#*/}"
      case "$rest" in */*) ;; *) return 0 ;; esac
      local name="${rest##*/}"; rest="${rest%/*}"; local owner="${rest##*/}"
      [ -n "$owner" ] && [ -n "$name" ] && printf '%s/%s' "$owner" "$name" ;;
    *@*:*)
      local rest="${u#*:}"; case "$rest" in */*) ;; *) return 0 ;; esac
      printf '%s/%s' "${rest%%/*}" "${rest##*/}" ;;
    */*)
      case "$u" in */*/*) return 0 ;; esac
      printf '%s' "$u" ;;
  esac
}

owner_ok() {  # <url-or-slug>
  local slug
  slug="$(slug_of_url "${1:-}")"
  [ "$slug" = LOCAL ] && return 0
  [ -n "$slug" ] || refuse "cannot verify the remote owner (unreadable remote '${1:-}') — a worker ships only to a repository the operator's registry claims"
  [ -r "$ROOT/bin/forge/warden-policy.py" ] || refuse "cannot verify the remote owner: bin/forge/warden-policy.py is missing"
  local why
  if why="$(python3 "$ROOT/bin/forge/warden-policy.py" owns "$slug" 2>&1 >/dev/null)"; then return 0; fi
  refuse "${why:-$slug is not in the operator registry}"
}

allow_kind() {  # <push|pr|merge-own> <mode>
  local kind="$1" mode="$2"
  case "$kind" in
    push)
      case "$mode" in report) refuse "the errand's delivery mode is report — it never pushes; write the report and stop" ;; esac
      return 0 ;;
    pr)
      case "$mode" in
        report) refuse "the errand's delivery mode is report — it opens no pull request" ;;
        branch) refuse "the errand's delivery mode is branch — it commits and pushes its branch, but opens no pull request (the helm gathers it)" ;;
      esac
      return 0 ;;
    merge-own)
      case "$mode" in merge) return 0 ;; esac
      return 1 ;;
  esac
  return 0
}

check_push_common() {  # <remote> [url]
  local remote="${1:-}" url="${2:-}" id mode
  id="$(errand_id)"
  mode="$(get_mode "$id")"
  [ -n "$id" ] || [ -n "$mode" ] || return 0   # the operator's own push is never held by a worker's record
  [ -n "$mode" ] || mode="branch"
  allow_kind push "$mode"
  if [ -z "$url" ]; then
    case "$remote" in
      ""|origin) url="$(git remote get-url "${remote:-origin}" 2>/dev/null || true)" ;;
      *://*|/*|./*|../*|*@*:*) url="$remote" ;;
      *) url="$(git remote get-url "$remote" 2>/dev/null || true)" ;;
    esac
  fi
  [ -n "$url" ] || refuse "cannot verify the remote owner (no remote URL)"
  owner_ok "$url"
}

check_push_args() {  # git push [options] [remote] [refspecs]
  local repo="" remote="" positional=0 a
  while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
      --repo) repo="${1:-}"; [ $# -gt 0 ] && shift ;;
      --repo=*) repo="${a#--repo=}" ;;
      -o|--push-option|--receive-pack|--exec) [ $# -gt 0 ] && shift ;;
      -*) ;;
      *)
        if [ "$positional" = 0 ]; then remote="$a"; positional=1; fi ;;
    esac
  done
  [ -n "$repo" ] && remote="$repo"
  [ -n "$remote" ] || remote="origin"
  check_push_common "$remote"
}

check_pr() {
  local repo="" a prev="" id mode
  for a in "$@"; do
    if [ "$prev" = 1 ]; then repo="$a"; prev=""; continue; fi
    case "$a" in
      -R|--repo) prev=1 ;;
      --repo=*) repo="${a#--repo=}" ;;
    esac
  done
  id="$(errand_id)"
  mode="$(get_mode "$id")"
  [ -n "$id" ] || [ -n "$mode" ] || return 0
  [ -n "$mode" ] || mode="branch"
  allow_kind pr "$mode"
  [ -n "$repo" ] || repo="$(git remote get-url origin 2>/dev/null || true)"
  [ -n "$repo" ] || refuse "cannot verify the remote owner (no repository named and no origin remote)"
  owner_ok "$repo"
}

cmd="${1:-}"; shift || true
case "$cmd" in
  id) errand_id; printf '\n' ;;
  canonical) canonical "${1:-}"; printf '\n' ;;
  infer) infer_text "${1:-}"; printf '\n' ;;
  get)
    id=""; while [ $# -gt 0 ]; do case "$1" in --id) id="${2:-}"; shift 2 ;; *) shift ;; esac; done
    get_mode "$id"; printf '\n' ;;
  allow)
    kind="${1:-}"; shift || true; id=""
    while [ $# -gt 0 ]; do case "$1" in --id) id="${2:-}"; shift 2 ;; *) shift ;; esac; done
    mode="$(get_mode "$id")"
    if [ -z "$mode" ] && [ -z "$id" ] && [ -z "$(errand_id)" ]; then exit 0; fi
    [ -n "$mode" ] || mode="branch"
    allow_kind "$kind" "$mode" || exit 1
    exit 0 ;;
  owner) owner_ok "${1:-}"; exit 0 ;;
  check-push) check_push_common "${1:-}" "${2:-}"; exit 0 ;;
  check-push-args) check_push_args "$@"; exit 0 ;;
  check-push-hook)
    # git pre-push: $1 remote name, $2 remote url; refs arrive on stdin but are not needed for owner/mode.
    cat >/dev/null 2>&1 || true
    check_push_common "${1:-origin}" "${2:-}"; exit 0 ;;
  check-pr) check_pr "$@"; exit 0 ;;
  -h|--help|"") sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) printf 'error: unknown verb %s\nhelp: delivery-mode.sh get|id|canonical|infer|allow|owner|check-push|check-push-args|check-pr\n' "$cmd" >&2; exit 2 ;;
esac
