#!/usr/bin/env bash
# test_desk_finished_hand.sh — a worker that filed its report and left is not a hand the desk lost to a restart (P-0082).
# A temp state dir and a saved inventory: no real pane is read.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/state/eindri-reports" "$T/state/errands"
printf '{"panes":[{"pane":"w1:p1","session":"","cwd":"/x/.yggdrasil/canary-1"},{"pane":"w1:p2","session":"","cwd":"/x/.yggdrasil/errand-2"},{"pane":"w1:p3","session":"","cwd":"/x/.yggdrasil/errand-3"}]}\n' >"$T/inv.json"
printf '{"result":{"agents":[]}}\n' >"$T/agents.json"
printf 'done: beat written\n' >"$T/state/eindri-reports/canary-1.md"
printf '2026-12-15T00:00:00Z\treported\tdone\n' >"$T/state/errands/errand-3.life"
out="$(YMIR_STATE_DIR="$T/state" YMIR_DESK_INVENTORY="$T/inv.json" YMIR_DESK_AGENTS_JSON="$T/agents.json" YMIR_DESK_TSV=1 \
  bash "$ROOT/bin/seat/desk-inventory.sh" lost 2>&1)"
fail=0
case "$out" in *w1:p1*) printf 'not ok - a finished worker is called lost: %s\n' "$out"; fail=1 ;; *) printf 'ok - a finished worker is not lost\n' ;; esac
case "$out" in *w1:p3*) printf 'not ok - a reported errand in the lifecycle record is called lost: %s\n' "$out"; fail=1 ;; *) printf 'ok - a reported errand is not lost (one lifecycle record)\n' ;; esac
case "$out" in *w1:p2*) printf 'ok - a worker with no report is still lost\n' ;; *) printf 'not ok - the real loss is missing: %s\n' "$out"; fail=1 ;; esac
exit "$fail"
