#!/usr/bin/env bash
# card:
#   id: project-ledger-daily
#   does: scan every project copy on this machine into the fleet's project ledger, run a dry-run clean, and wake the helm once when work is unpushed or a disk is under the law; never deletes
#   when: daily ledger scan; which copies hold unpushed work; is the disk under the law
#   run: bin/time/nornir-job-project-ledger.sh
#   effect: read, write, network
#   test: tests/test_project_ledger.sh
#   reason: reap-watch counts worktrees of listed repositories; this row keeps the ledger of every copy current and says when work is at risk
# end card
# nornir-job-project-ledger.sh — the ledger's daily round on this machine.
#
# 1. `projects.sh scan` — records every copy under the known roots in hodd/identity/project-copies/<machine>.yaml
#    and ships it through bin/vault/home-sync.sh.
# 2. `projects.sh clean` — a DRY RUN; its plan is kept in the state shelf for the operator to read. Nothing is deleted.
# 3. `projects.sh page --ship` — the Markdown page for people.
# 4. `projects.sh digest` — when a copy holds unpushed or uncommitted work nobody claims, or a disk is under the law,
#    ONE wake goes to the helm with the digest's lines.
#
# Exit: 0 quiet · 3 the wake went · 1 the scan failed.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-project-ledger.sh — the ledger'"'"'s daily round on this machine.'; exit 0 ;; esac; fi
set -u
ROOT="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/../..")"
P="$ROOT/bin/records/projects.sh"
# low priority, CPU and disk: a scan walks every repository and must never crowd a busy machine.
# `ionice` is Linux-only, so it is used only where it exists: on a seat without it (macOS) the round still runs
# (RULES/05: a GNU-only caller may fall, never rise). The seat's own build-nice.sh is preferred, because it also
# knows the darwin road.
low() {
  if [ -x "$ROOT/bin/agents/build-nice.sh" ]; then "$ROOT/bin/agents/build-nice.sh" -- "$@"
  elif command -v ionice >/dev/null 2>&1; then nice -n 19 ionice -c3 "$@"
  else nice -n 19 "$@"; fi
}
low timeout 3600 bash "$P" scan || { printf 'project-ledger: the scan failed\n' >&2; exit 1; }
# shellcheck source=/dev/null
. "$ROOT/bin/vault/hoard-lib.sh"
hoard_state_dir STATE 2>/dev/null || STATE="${XDG_STATE_HOME:-$HOME/.local/state}/ymir"
mkdir -p "$STATE"
low timeout 1800 bash "$P" clean >"$STATE/project-ledger-clean-plan.txt" 2>&1 || true
timeout 300 bash "$P" page --ship >/dev/null 2>&1 || true
said="$(bash "$P" digest)"; rc=$?
if [ "$rc" = 3 ] && [ -n "$said" ]; then
  printf '%s\n' "$said"
  # shellcheck source=/dev/null
  . "$ROOT/bin/agents/eindri-wake-lib.sh" || exit 1
  hoard_state_dir EINDRI_STATE
  eindri_queue_wake "project ledger ($(hostname -s)): $(printf '%s' "$said" | tr '\n' ' ') — the dry-run plan: $STATE/project-ledger-clean-plan.txt" || exit 1
  exit 3
fi
exit 0
