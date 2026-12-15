#!/usr/bin/env bash
# nornir-job-tmp-sweep.sh — the hourly look at the temp directory: sweep what is old, wake the helm when it is still full.
#
# Runs `bin/forge/housekeeping.sh tmp --yes`: Claude Code task outputs and finished errand scratch older than two days
# go, and nothing a live process holds or a running errand owns. If inode use is still at or over 80% afterwards
# (the tmpfs ran out of inodes on 2026-12-04 and gcc could not make a temp file), the helm is woken once per hour
# through its wake queue. A healthy temp directory is silent. This is a row on the schedule, not a daemon.
# Exit: 0 healthy · 3 still full (the wake went) · 1 the door failed.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-tmp-sweep.sh — the hourly look at the temp directory: sweep what is old, wake the helm when it is still full.'; exit 0 ;; esac; fi
set -u
HERE="$(dirname "${BASH_SOURCE[0]}")"; ROOT="$(readlink -f "$HERE/../..")"
HK="$ROOT/bin/forge/housekeeping.sh"
[ -x "$HK" ] || { printf 'tmp-sweep-job: the door is missing at %s\n' "$HK" >&2; exit 1; }
out="$(timeout 600 "$HK" tmp --yes 2>&1)"; rc=$?
case "$rc" in
  0) exit 0 ;;
  3) pct="$(printf '%s\n' "$out" | tail -1 | cut -d, -f5)"; mb="$(printf '%s\n' "$out" | tail -1 | cut -d, -f8)"
     printf '%s\n' "$out"
     if [ -r "$ROOT/bin/agents/eindri-wake-lib.sh" ]; then
       . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null; hoard_state_dir EINDRI_STATE 2>/dev/null
       mark="$EINDRI_STATE/.tmp-inode-wake"
       if [ -z "$(find "$mark" -mmin -60 2>/dev/null)" ]; then
         . "$ROOT/bin/agents/eindri-wake-lib.sh"
         eindri_queue_wake "the temp directory is still full after the sweep (${pct:-?}% of its inodes, ${mb:-?} MB used) — look for what fills it: bin/forge/housekeeping.sh tmp" report
         : >"$mark"
       fi
     fi
     exit 3 ;;
  *) printf '%s\n' "$out" >&2; exit 1 ;;
esac
