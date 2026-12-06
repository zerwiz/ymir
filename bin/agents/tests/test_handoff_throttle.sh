#!/usr/bin/env bash
# test_handoff_throttle.sh — the arm's 5 s sweep walks the seal watch and the liveness sweep on their own clocks
# (2026-12-06). Box-watch named the heart's watcher as its top CPU: every tick ran `pr-seal.sh watch` (a
# `gh pr list` over the network) and the liveness sweep. Fenced: a copy of the sweep in a temp tree, with stub
# pr-seal and liveness doors that count their calls, and a temp state dir. Nothing real is read or written.
#
#   · three back-to-back sweeps call each stub once (the first sweep), not three times
#   · with the interval set to 0, every sweep calls them (the old behaviour, on request)
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/handoff-throttle.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
mkdir -p "$TMP/tree/bin/agents" "$TMP/tree/bin/vault" "$TMP/state/eindri-reports"
cp "$ROOT/bin/agents/eindri-handoff.sh" "$ROOT/bin/agents/eindri-wake-lib.sh" "$TMP/tree/bin/agents/"
cp "$ROOT/bin/vault/hoard-lib.sh" "$TMP/tree/bin/vault/"
for d in pr-seal eindri-liveness; do
  printf '#!/bin/sh\necho call >>"%s/%s.calls"\nexit 0\n' "$TMP" "$d" >"$TMP/tree/bin/agents/$d.sh"
  chmod +x "$TMP/tree/bin/agents/$d.sh"
done
sweep() {
  env YMIR_HOME="$TMP/home" YMIR_STATE_DIR="$TMP/state" BROKK_STATE_OVERRIDE="$TMP/state" "$@" \
    bash "$TMP/tree/bin/agents/eindri-handoff.sh" sweep >/dev/null 2>&1
}
count() { wc -l <"$TMP/$1.calls" 2>/dev/null | tr -d ' ' || echo 0; }
sweep; sweep; sweep
[ "$(count pr-seal)" = 1 ] && ok "three sweeps walked the seal watch once" || bad "the seal watch ran $(count pr-seal) times"
[ "$(count eindri-liveness)" = 1 ] && ok "three sweeps walked the liveness sweep once" || bad "liveness ran $(count eindri-liveness) times"
rm -f "$TMP"/*.calls
sweep EINDRI_SEAL_EVERY=0 EINDRI_LIVENESS_EVERY=0; sweep EINDRI_SEAL_EVERY=0 EINDRI_LIVENESS_EVERY=0
[ "$(count pr-seal)" = 2 ] && [ "$(count eindri-liveness)" = 2 ] && ok "interval 0 walks both on every sweep" \
  || bad "interval 0: seal $(count pr-seal), liveness $(count eindri-liveness)"
exit "$fail"
