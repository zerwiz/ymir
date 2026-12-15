#!/usr/bin/env bash
# build-cache-reap.sh — the hourly look at the build cache: drop the least recently used target until the
# cache is under its cap, and wake the helm when the disk is still short of the floor.
# card:
#   id: build-cache-reap
#   does: reap the shared build cache under its cap, and wake the helm once an hour while free space is under the build floor
#   when: build cache over its cap; disk filling from cargo targets; schedule the build-cache reap
#   run: bin/engine/build-cache-reap.sh
#   effect: read, write
#   test: bin/engine/tests/test_build_budget.sh
#   reason: plan 436 — deleting targets by hand fixed nothing (P-0143): the reap has to be a row on the schedule
# end card
#
# `bin/engine/build-cache.sh reap` does the work: it reads config/builds.yaml (cap 40 GiB by default),
# measures every candidate target (the shared cache's, and the legacy per-worktree cargo targets it
# replaces), and removes the least recently used until the whole cache is under the cap. A target a
# live process holds or one touched within `min_age_min` is never removed — a running build is safe.
#
# Then it asks the disk: is free space on the cache's filesystem still under the build floor
# (P-0173 measured 90 MB free of 468 GB)? If so the helm is woken once an hour through its wake
# queue, naming the reap and the free space. A healthy disk is silent. This is a row on the schedule,
# not a daemon.
#
# Exit: 0 healthy or reaped · 3 still under the floor (the wake went) · 1 the door failed.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'build-cache-reap.sh — the hourly look at the build cache: reap the least recently used under the cap, wake the helm while free space is under the build floor.'; exit 0 ;; esac; fi
set -u
HERE="$(dirname "${BASH_SOURCE[0]}")"; ROOT="$(readlink -f "$HERE/../..")"
BC="$ROOT/bin/engine/build-cache.sh"
[ -x "$BC" ] || { printf 'build-cache-reap: the door is missing at %s\n' "$BC" >&2; exit 1; }

out="$("$BC" reap 2>&1)"; rc=$?
[ "$rc" = 0 ] || { printf '%s\n' "$out" >&2; exit 1; }

# the free-space floor, measured on the cache's own filesystem
row="$(printf '%s\n' "$out" | sed -n 2p)"
cap="$(printf '%s' "$row" | cut -d, -f2 | tr -d '"')"
after="$(printf '%s' "$row" | cut -d, -f4 | tr -d '"')"
removed="$(printf '%s' "$row" | cut -d, -f6 | tr -d '"')"
check_out="$("$BC" check --quiet 2>&1)"; crc=$?
if [ "$crc" = 0 ]; then
  # a healthy disk says nothing; a reap that moved something is still worth one line in the log
  [ "${removed:-0}" = 0 ] && exit 0
  printf '%s\n' "$out"
  exit 0
fi

printf '%s\n' "$out"
printf '%s\n' "$check_out" >&2
if [ -r "$ROOT/bin/agents/eindri-wake-lib.sh" ]; then
  # shellcheck disable=SC1091
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
  hoard_state_dir EINDRI_STATE 2>/dev/null || EINDRI_STATE="${YMIR_STATE_DIR:-$HOME/.local/state/ymir}"
  mark="$EINDRI_STATE/.build-cache-wake"
  if [ -z "$(find "$mark" -mmin -60 2>/dev/null)" ]; then
    # shellcheck disable=SC1091
    . "$ROOT/bin/agents/eindri-wake-lib.sh"
    eindri_queue_wake "the build cache is under its disk floor after the reap: ${check_out//$'\n'/ } — reap or free space: bin/engine/build-cache.sh status" report
    mkdir -p "$EINDRI_STATE" 2>/dev/null || true
    : >"$mark"
  fi
fi
exit 3
