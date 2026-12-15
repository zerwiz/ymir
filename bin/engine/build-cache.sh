#!/usr/bin/env bash
# build-cache.sh — a build keeps no private target: one shared, capped cache per project, and a build
# refuses to start when the disk is nearly full.
# card:
#   id: build-cache
#   does: give every build one shared capped target per project (CARGO_TARGET_DIR), refuse under the disk floor, reap the least recently used under the cap
#   when: build filled the disk; cargo target per errand; disk full before a build; reap build cache; build budget
#   run: bin/engine/build-cache.sh check
#   effect: read, write
#   test: bin/engine/tests/test_build_budget.sh
#   reason: plan 436 — four builds filled four disks in two days (P-0045, P-0091, P-0143, P-0173, P-0190, P-0193)
# end card
#
# The class this closes: a build wrote where its tool wrote (`target/`, `~/.cache`, `/tmp`), nothing
# reaped a finished one, and the only warning was a growth-rate alarm that fired after the damage.
# Now the disk is a budget: the numbers live in `config/builds.yaml` (the live copy in
# <home>/config/builds.yaml, env overrides every one), every heavy step passes through
# `bin/agents/build-nice.sh` (which calls `check` and exports `env-pairs`), and the hourly row
# `bin/engine/build-cache-reap.sh` drops the least recently used target until the cache is under the cap.
#
# Usage:
#   build-cache.sh check [--need GB] [--quiet]   may a build start here? exit 1 under the floor (it says why)
#   build-cache.sh env [project]                 `export KEY=VALUE` lines for the shell (eval it)
#   build-cache.sh env-pairs [project]           `KEY=VALUE` lines for `env` (agent-scope.sh)
#   build-cache.sh target [project]              the shared target dir this project builds into
#   build-cache.sh reap [--cap GB] [--dry-run]   drop least recently used until under the cap; never a held or fresh target
#   build-cache.sh status                        the cache, its cap, the free space and every candidate target
#   build-cache.sh limits                        the resolved numbers and where they came from
#   build-cache.sh tmp-max-gb                    the temp filesystem's size cap (config tmp_max_gb, 0 = off)
#
# Env (Rule 07: env first, then <home>/config/builds.yaml, then the tracked config/builds.yaml):
#   YMIR_BUILD_CACHE           the cache root      (config `cache_root`, default $HOME/.cache/ymir-builds)
#   YMIR_BUILD_CACHE_CAP_GB    the cap, GiB       (config `cap_gb`, default 40; decimals accepted)
#   YMIR_BUILD_FLOOR_GB        free space a build needs to start, GiB (config `floor_gb`, default 25)
#   YMIR_BUILD_MIN_AGE_MIN     a target touched this recently is never reaped (config `min_age_min`, default 30)
#   YMIR_BUILD_PROJECT         the project name   (default: the repo's main clone name, so every worktree shares one)
#
# Exit: 0 ok · 1 a refusal (under the floor) · 2 usage.
set -u

VERSION="1.0.0"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() { sed -n '2,38p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit "${1:-0}"; }

_home() {
  if [ -n "${YMIR_HOME:-}" ]; then printf '%s' "$YMIR_HOME"; return 0; fi
  local lib="$ROOT/bin/vault/hoard-lib.sh" h=""
  if [ -r "$lib" ]; then
    # shellcheck disable=SC1090
    . "$lib" >/dev/null 2>&1
    ymir_home_root h 2>/dev/null || true
  fi
  printf '%s' "${h:-$HOME/Documents/ymirhome}"
}

_cfg_file() {
  local h; h="$(_home)"
  if [ -r "$h/config/builds.yaml" ]; then printf '%s' "$h/config/builds.yaml"; return 0; fi
  printf '%s' "$ROOT/config/builds.yaml"
}

_cfg() {  # <key> <default>
  local key="$1" def="${2-}" v="" f
  f="$(_cfg_file)"
  if [ -r "$f" ]; then
    v="$(awk -v k="$key" '
      /^[[:space:]]*#/ { next }
      { line=$0; sub(/[[:space:]]*#.*/, "", line); i=index(line, ":"); if (i < 2) next
        n=substr(line, 1, i-1); gsub(/[[:space:]]/, "", n); if (n != k) next
        v=substr(line, i+1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); gsub(/^["\047"'"'"']|["\047"'"'"']$/, "", v)
        print v; exit }' "$f")"
  fi
  [ -n "$v" ] || v="$def"
  v="${v/#\~/$HOME}"; v="${v//\$HOME/$HOME}"
  printf '%s' "$v"
}

cache_root() { printf '%s' "${YMIR_BUILD_CACHE:-$(_cfg cache_root "$HOME/.cache/ymir-builds")}"; }
cap_gb()     { printf '%s' "${YMIR_BUILD_CACHE_CAP_GB:-$(_cfg cap_gb 40)}"; }
floor_gb()   { printf '%s' "${YMIR_BUILD_FLOOR_GB:-$(_cfg floor_gb 25)}"; }
min_age()    { printf '%s' "${YMIR_BUILD_MIN_AGE_MIN:-$(_cfg min_age_min 30)}"; }
tmp_max_gb() { printf '%s' "${YMIR_TMP_MAX_GB:-$(_cfg tmp_max_gb 0)}"; }

_project() {  # [name] → a token safe for one path component
  local p="${1:-${YMIR_BUILD_PROJECT:-}}" d=""
  if [ -z "$p" ]; then
    # the MAIN clone's name, never the worktree's: every worktree of one project shares one target
    d="$(git -C "${PWD:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
    case "$d" in */.git) p="$(basename "$(dirname "$d")")" ;; esac
  fi
  [ -n "$p" ] || p="$(basename "${PWD:-.}")"
  printf '%s' "$p" | tr -c 'A-Za-z0-9._-' '-' | sed 's/^-\{1,\}//; s/-\{1,\}$//'
}

target_dir() { printf '%s/%s' "$(cache_root)" "$(_project "${1-}")"; }

free_gib() {  # <path> → whole GiB free on its filesystem (empty when it cannot be measured)
  local p="$1" kb
  while [ -n "$p" ] && [ ! -e "$p" ]; do p="$(dirname "$p")"; done
  [ -e "$p" ] || p=/
  kb="$(df -Pk "$p" 2>/dev/null | awk 'NR==2{print $4}')"
  case "$kb" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s' "$((kb / 1048576))"
}

env_pairs() {  # [project]
  local root tgt
  root="$(cache_root)"; tgt="$(target_dir "${1-}")"
  printf 'YMIR_BUILD_CACHE=%s\n' "$root"
  printf 'CARGO_TARGET_DIR=%s\n' "$tgt"
  printf 'SCCACHE_DIR=%s\n' "$root/.sccache"
  if command -v sccache >/dev/null 2>&1; then printf 'RUSTC_WRAPPER=sccache\n'; fi
}

do_check() {  # [--need GB] [--quiet]
  local need="" quiet=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --need) need="${2:-}"; shift 2 ;;
      --quiet) quiet=1; shift ;;
      *) printf 'error: check: unknown argument %s\n' "$1" >&2; exit 2 ;;
    esac
  done
  [ -n "$need" ] || need="$(floor_gb)"
  local root tmp f_root f_tmp bad=0
  root="$(cache_root)"; tmp="${TMPDIR:-/tmp}"
  f_root="$(free_gib "$root" || printf '')"
  f_tmp="$(free_gib "$tmp" || printf '')"
  _short() {  # <label> <path> <free>
    local label="$1" path="$2" f="$3"
    if [ -z "$f" ]; then printf 'unmeasured' ; return 0; fi
    if awk -v f="$f" -v n="$need" 'BEGIN{exit !(f + 0 < n + 0)}'; then printf 'refused'; else printf 'ok'; fi
  }
  local v_root v_tmp
  v_root="$(_short cache "$root" "$f_root")"; v_tmp="$(_short tmp "$tmp" "$f_tmp")"
  case "$v_root" in refused) bad=1 ;; esac
  case "$v_tmp" in refused) bad=1 ;; esac
  if [ "$quiet" = 1 ]; then
    if [ "$bad" = 1 ]; then
      printf 'build-cache: REFUSED — a build needs %s GiB free and there is not enough: cache filesystem %s GiB free (%s), tmp %s GiB free (%s)\n' \
        "$need" "${f_root:-?}" "$root" "${f_tmp:-?}" "$tmp" >&2
      printf '  free space first, or reap: bin/engine/build-cache.sh reap\n' >&2
      return 1
    fi
    return 0
  fi
  printf 'build_budget[2]{path,free_gib,need_gib,verdict}:\n'
  printf '  "%s","%s","%s","%s"\n' "$root" "${f_root:-?}" "$need" "$v_root"
  printf '  "%s","%s","%s","%s"\n' "$tmp" "${f_tmp:-?}" "$need" "$v_tmp"
  return "$bad"
}

_held_file() {  # <out> — every path a live process stands in or has open (Linux /proc), one per line
  local out="$1"
  : >"$out"
  [ -d /proc ] || return 0
  find /proc/[0-9]*/fd /proc/[0-9]*/cwd /proc/[0-9]*/root -maxdepth 1 -type l -printf '%l\n' 2>/dev/null \
    | awk '/^\//' | sort -u >"$out" || true
}

_is_held() {  # <dir> <held-file>
  awk -v d="$1" '
    BEGIN { p = d; sub(/\/+$/, "", p); pd = p "/" }
    { if ($0 == p || index($0, pd) == 1) { f = 1; exit } }
    END { exit !f }' "$2"
}

_size_kb() { local k; k="$(du -sk "$1" 2>/dev/null | awk 'NR==1{print $1}')"; printf '%s' "${k:-0}"; }

_mtime() {  # <dir> — newest mtime under it (epoch seconds)
  local m
  m="$(find "$1" -printf '%T@\n' 2>/dev/null | sort -n | tail -1)" || true
  m="${m%%.*}"; case "$m" in ''|*[!0-9]*) m=0 ;; esac
  printf '%s' "$m"
}

_candidates() {  # <held-file> → TSV: <mtime> <size_kb> <path> for every reaped-able target, oldest first
  local root held="$1" out="$2" d g lr
  : >"$out"
  root="$(cache_root)"
  if [ -d "$root" ]; then
    for d in "$root"/*; do
      [ -d "$d" ] || continue
      [ -L "$d" ] && continue
      printf '%s\t%s\t%s\n' "$(_mtime "$d")" "$(_size_kb "$d")" "$d" >>"$out"
    done
  fi
  local roots globs gr
  roots="$(_cfg legacy_roots "")"
  globs="$(_cfg legacy_globs "")"
  if [ -n "$roots" ] && [ -n "$globs" ]; then
    for lr in $roots; do
      [ -d "$lr" ] || continue
      for g in $globs; do
        for d in "$lr"/$g; do
          [ -d "$d" ] || continue
          [ -L "$d" ] && continue
          printf '%s\t%s\t%s\n' "$(_mtime "$d")" "$(_size_kb "$d")" "$d" >>"$out"
        done
      done
    done
  fi
  sort -n -k1,1 "$out" | awk -F'\t' -v held="$held" '
    BEGIN { while ((getline h < held) > 0) H[h] = 1 }
    { p = $3; sub(/\/+$/, "", p); sep = p "/"
      for (h in H) if (h == p || index(h, sep) == 1) next
      if (seen[$3]++) next
      print }' >"$out.u" && mv "$out.u" "$out"
}

do_reap() {  # [--cap GB] [--dry-run]
  local cap="" dry=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --cap) cap="${2:-}"; shift 2 ;;
      --dry-run) dry=1; shift ;;
      *) printf 'error: reap: unknown argument %s\n' "$1" >&2; exit 2 ;;
    esac
  done
  [ -n "$cap" ] || cap="$(cap_gb)"
  local cap_kb; cap_kb="$(awk -v g="$cap" 'BEGIN{printf "%d", g * 1048576}')"
  local T; T="$(mktemp -d)" || exit 2
  local held="$T/held" cand="$T/cand" now min_age_s
  _held_file "$held"
  _candidates "$held" "$cand"
  now="$(date +%s)"; min_age_s=$(( $(min_age) * 60 ))
  local total=0 mt sz p
  while IFS=$'\t' read -r mt sz p; do total=$(( total + sz )); done <"$cand"
  local before="$total" dropped=0 dropped_kb=0 kept_fresh=0
  local removed_list="" kept_list=""
  while IFS=$'\t' read -r mt sz p; do
    if [ "$total" -le "$cap_kb" ]; then
      kept_list="${kept_list}${kept_list:+, }\"$p\""
      continue
    fi
    if [ "$min_age_s" -gt 0 ] && [ "$(( now - mt ))" -lt "$min_age_s" ]; then
      kept_fresh=$((kept_fresh + 1))
      kept_list="${kept_list}${kept_list:+, }\"$p\""
      continue
    fi
    if [ "$dry" = 1 ]; then
      total=$(( total - sz ))
    else
      if rm -rf -- "$p" 2>/dev/null && [ ! -e "$p" ]; then total=$(( total - sz )); else
        kept_list="${kept_list}${kept_list:+, }\"$p\""; continue
      fi
    fi
    dropped=$((dropped + 1)); dropped_kb=$((dropped_kb + sz))
    removed_list="${removed_list}${removed_list:+, }\"$p\""
  done <"$cand"
  printf 'build_cache_reap[1]{root,cap_gib,total_gib_before,total_gib_after,removed_gib,removed,kept_fresh,%s}:\n' \
    "$([ "$dry" = 1 ] && printf would_remove || printf removed_paths)"
  printf '  "%s","%s","%.2f","%.2f","%.2f","%s","%s","%s"\n' \
    "$(cache_root)" "$cap" "$(awk -v k="$before" 'BEGIN{print k/1048576}')" \
    "$(awk -v k="$total" 'BEGIN{print k/1048576}')" "$(awk -v k="$dropped_kb" 'BEGIN{print k/1048576}')" \
    "$dropped" "$kept_fresh" "$removed_list"
  rm -rf "$T"
  return 0
}

do_status() {
  local root cap fl free_r root_free
  root="$(cache_root)"; cap="$(cap_gb)"; fl="$(floor_gb)"
  root_free="$(free_gib "$root" || printf '?')"
  local T; T="$(mktemp -d)"; local cand="$T/cand"
  _held_file "$T/held"; _candidates "$T/held" "$cand"
  local n=0 total=0 mt sz p
  while IFS=$'\t' read -r mt sz p; do n=$((n+1)); total=$((total+sz)); done <"$cand"
  printf 'build_cache[1]{root,cap_gib,floor_gib,free_gib,targets,total_gib}:\n'
  printf '  "%s","%s","%s","%s","%s","%.2f"\n' "$root" "$cap" "$fl" "${root_free:-?}" "$n" \
    "$(awk -v k="$total" 'BEGIN{print k/1048576}')"
  printf 'build_cache_targets[%s]{last_use,gib,path}:\n' "$n"
  while IFS=$'\t' read -r mt sz p; do
    printf '  "%s","%.2f","%s"\n' "$(date -d "@$mt" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || printf '%s' "$mt")" \
      "$(awk -v k="$sz" 'BEGIN{print k/1048576}')" "$p"
  done <"$cand"
  rm -rf "$T"
  return 0
}

do_limits() {
  printf 'build_cache_limits[1]{key,value,source}:\n'
  local k v
  for k in cache_root cap_gb floor_gb min_age_min; do
    case "$k" in
      cache_root) v="$(cache_root)" ;;
      cap_gb) v="$(cap_gb)" ;;
      floor_gb) v="$(floor_gb)" ;;
      min_age_min) v="$(min_age)" ;;
    esac
    printf '  "%s","%s","%s"\n' "$k" "$v" "$(_cfg_file)"
  done
  printf '  "project","%s","%s"\n' "$(_project "")" "YMIR_BUILD_PROJECT or the main clone's name"
  return 0
}

while [ $# -gt 0 ]; do
  case "$1" in
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    -h|--help) usage 0 ;;
    check) shift; do_check "$@"; exit $? ;;
    env) shift; env_pairs "${1-}" | while IFS= read -r kv; do printf 'export %s="%s"\n' "${kv%%=*}" "${kv#*=}"; done; exit 0 ;;
    env-pairs) shift; env_pairs "${1-}"; exit 0 ;;
    target) shift; target_dir "${1-}"; printf '\n'; exit 0 ;;
    reap) shift; do_reap "$@"; exit $? ;;
    status) shift; do_status; exit $? ;;
    tmp-max-gb) shift; tmp_max_gb; printf '\n'; exit 0 ;;
    limits) shift; do_limits; exit $? ;;
    -*) printf 'error: unknown option %s\nhelp: build-cache.sh --help\n' "$1" >&2; exit 2 ;;
    *)  printf 'error: unknown action %s\nhelp: build-cache.sh --help\n' "$1" >&2; exit 2 ;;
  esac
done
usage 2
