#!/usr/bin/env bash
# nornir-job-eindri-liveness.sh — the five-minute question: is each seated worker's pane still a worker?
#
# Runs `bin/agents/eindri-liveness.sh sweep`. A seat whose pane closed or whose agent exited without a terminal word is
# corrected and the helm is woken; so is a Claude session restored without its seat permissions (bin/agents/eindri-revive.sh
# restarts it). Until now this ran only inside the arm's handoff cycle, so a closed pane went unseen when that cycle did not run.
# Then the worker scopes are reaped (bin/seat/seat-reap.sh --scopes, plan 421).
# A healthy fleet is silent. Exit: 0 every seat alive · 3 a seat was found dead or unpermitted (the wake went) · 1 the door failed.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-eindri-liveness.sh — the five-minute question: is each seated worker'"'"'s pane still a worker?'; exit 0 ;; esac; fi
set -u
HERE="$(dirname "${BASH_SOURCE[0]}")"; ROOT="$(readlink -f "$HERE/../..")"
DOOR="$ROOT/bin/agents/eindri-liveness.sh"
[ -x "$DOOR" ] || { printf 'eindri-liveness-job: the door is missing at %s\n' "$DOOR" >&2; exit 1; }
out="$(timeout 240 "$DOOR" sweep 2>&1)"; rc=$?
# Plan 421, on this same clock (no second daemon): a worker scope whose worker ended is emptied, and an idle worker
# (past YMIR_REAP_IDLE_SECS, default 30 min after its last report) loses the browsers, test servers and gateways it
# started. Silent unless something was stopped.
REAP="$ROOT/bin/seat/seat-reap.sh"
if [ -x "$REAP" ]; then
  reaped="$(timeout 120 "$REAP" --scopes 2>/dev/null | grep -E '^  ".*","(ended|idle)",[1-9]')"
  [ -n "$reaped" ] && printf 'eindri-liveness-job: worker scopes reaped\n%s\n' "$reaped"
fi
case "$rc" in
  0) exit 0 ;;
  3) printf '%s\n' "$out"; exit 0 ;;
  *) printf '%s\n' "$out" >&2; exit 1 ;;
esac
