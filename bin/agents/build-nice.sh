#!/usr/bin/env bash
# build-nice.sh — a build, a type-check, a test suite or a package step that never takes the machine.
# card:
#   id: build-nice
#   does: run one heavy command at low priority under a CPU and IO ceiling; output and exit code pass through
#   when: a worker builds, type-checks, runs a test suite or packages; the box is loaded; a build took the desk
#   run: bin/agents/build-nice.sh -- npm run typecheck
#   effect: read, write
#   test: bin/agents/tests/test_build_nice.sh
#   reason: plan 421 — one worker's builds and its idle browser drove a 16-core desk to load 22
# end card
#
# Usage:
#   build-nice.sh [--name UNIT] -- <command...>   run it under the ceiling
#   build-nice.sh ceiling                          the numbers this machine gives, and the road it would take
#   build-nice.sh props                            the systemd properties, one `-p` pair per line (agent-scope.sh)
#
# THE DISK BUDGET (plan 436): the heavy step is also the build DOOR, so it carries the build's disk
# budget (bin/engine/build-cache.sh): it refuses to start under the free-space floor (25 GiB by
# default, config/builds.yaml, YMIR_BUILD_FLOOR_GB) and names why, and it exports the one shared,
# capped target per project (CARGO_TARGET_DIR=$YMIR_BUILD_CACHE/<project>) so no build keeps a
# private target under ~/.cache. Refusal exits 3; a check of the budget alone is `build-cache.sh check`.
# YMIR_BUILD_NICE_DRY=1 prints the line and does not run, so it does not check the floor.
#
# The ceiling (Rule 07: sized from the machine at run time, every number overridable):
#   CPUWeight  20                     YMIR_BUILD_CPU_WEIGHT   the desk wins every fight for a core
#   CPUQuota   half the cores, as %   YMIR_BUILD_CPU_QUOTA    16 cores -> 800%: never more than half the box
#   IOWeight   20                     YMIR_BUILD_IO_WEIGHT
#   nice       15                     YMIR_BUILD_NICE
#
# The roads, chosen in this order:
#   inside   already inside a worker's ceiling scope (YMIR_CEILING_SCOPE names this process's own cgroup):
#            the command stays in that scope, so it is reaped with its worker, and only `nice` is added
#   scope    Linux with a user manager: `systemd-run --user --scope` with the ceiling, then `nice`
#   nice     Linux without systemd-run or a user bus: `nice -n 15 ionice -c3`
#   darwin   macOS: `nice -n 15 taskpolicy -b`
# YMIR_BUILD_NICE_DRY=1 prints the line instead of running it (tests). YMIR_BUILD_NICE_ROAD forces a road (tests).
#
# Exit: the command's own exit status (2 on usage).
set -u

VERSION="1.0.0"

usage() { sed -n '2,39p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

cores() {
  local n
  # the MACHINE's cores: `nproc` counts a cgroup's quota as cores, so inside a worker's scope it would halve twice
  n="$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 2)"
  case "$n" in ''|*[!0-9]*) n=2 ;; esac
  printf '%s' "$n"
}

WEIGHT="${YMIR_BUILD_CPU_WEIGHT:-20}"
QUOTA="${YMIR_BUILD_CPU_QUOTA:-$(( $(cores) * 50 ))%}"
case "$QUOTA" in *%) ;; *) QUOTA="${QUOTA}%" ;; esac
IOW="${YMIR_BUILD_IO_WEIGHT:-20}"
NICE="${YMIR_BUILD_NICE:-15}"

# in_ceiling_scope — this process already stands in a worker's ceiling scope (the env names it AND the
# kernel agrees, so a leaked variable outside that scope never skips the ceiling).
in_ceiling_scope() {
  [ -n "${YMIR_CEILING_SCOPE:-}" ] || return 1
  [ -r /proc/self/cgroup ] || return 1
  grep -q "/${YMIR_CEILING_SCOPE}\$" /proc/self/cgroup 2>/dev/null
}

user_manager() {
  command -v systemd-run >/dev/null 2>&1 || return 1
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl --user show-environment >/dev/null 2>&1
}

road() {
  [ -n "${YMIR_BUILD_NICE_ROAD:-}" ] && { printf '%s' "$YMIR_BUILD_NICE_ROAD"; return; }
  case "$(uname -s 2>/dev/null)" in
    Darwin) printf darwin; return ;;
  esac
  in_ceiling_scope && { printf inside; return; }
  user_manager && { printf scope; return; }
  printf nice
}

props() {
  printf -- '-p\nCPUWeight=%s\n-p\nCPUQuota=%s\n-p\nIOWeight=%s\n' "$WEIGHT" "$QUOTA" "$IOW"
}

NAME=""
while [ $# -gt 0 ]; do
  case "$1" in
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    -h|--help) usage 0 ;;
    ceiling)
      printf 'build-nice[1]{cpu_weight,cpu_quota,io_weight,nice,road}:\n  "%s","%s","%s","%s","%s"\n' \
        "$WEIGHT" "$QUOTA" "$IOW" "$NICE" "$(road)"
      exit 0 ;;
    props) props; exit 0 ;;
    --name) NAME="${2:-}"; shift 2 ;;
    --) shift; break ;;
    -*) printf 'error: unknown option %s\nhelp: build-nice.sh -- <command...>\n' "$1" >&2; exit 2 ;;
    *) break ;;
  esac
done

[ $# -gt 0 ] || { printf 'error: nothing to run\nhelp: build-nice.sh -- <command...>\n' >&2; exit 2; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BC="$ROOT/bin/engine/build-cache.sh"

# THE DISK BUDGET (plan 436): refuse under the floor, and hand the step the one shared target.
# A dry run only prints the line (tests), so it neither refuses nor exports.
if [ "${YMIR_BUILD_NICE_DRY:-0}" != 1 ] && [ -x "$BC" ]; then
  "$BC" check --quiet || exit 3
  while IFS= read -r _kv; do
    case "$_kv" in *=*) export "${_kv%%=*}=${_kv#*=}" ;; esac
  done < <("$BC" env-pairs 2>/dev/null || true)
fi

R="$(road)"
case "$R" in
  inside)
    set -- nice -n "$NICE" "$@" ;;
  scope)
    [ -n "$NAME" ] || NAME="ymir-build-${YMIR_ERRAND_ID:+$(printf '%s' "$YMIR_ERRAND_ID" | tr -c 'A-Za-z0-9_.-' '-')-}$$"
    mapfile -t _p < <(props)
    set -- systemd-run --user --scope --collect --quiet --unit="$NAME" "${_p[@]}" -- nice -n "$NICE" "$@" ;;
  darwin)
    if command -v taskpolicy >/dev/null 2>&1; then set -- nice -n "$NICE" taskpolicy -b "$@"
    else set -- nice -n "$NICE" "$@"; fi ;;
  *)
    if command -v ionice >/dev/null 2>&1; then set -- nice -n "$NICE" ionice -c3 "$@"
    else set -- nice -n "$NICE" "$@"; fi ;;
esac

if [ "${YMIR_BUILD_NICE_DRY:-0}" = 1 ]; then
  printf '%s\n' "$*"
  exit 0
fi
exec "$@"
