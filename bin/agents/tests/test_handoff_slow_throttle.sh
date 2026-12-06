#!/usr/bin/env bash
# test_handoff_slow_throttle.sh — the arm's sweep asks the slow questions at most once a minute (2026-12-06).
#
# Measured on two dev boxes: eindri-handoff.sh sweep ran eindri-liveness.sh sweep and pr-seal.sh watch on
# every 5 s arm cycle, ~2 s and hundreds of forks each time. Fenced: a copy of the sweep in a temp tree with
# fake liveness and seal doors that count their calls, a temp state dir. Nothing real is read or written.
#
#   · the first sweep asks both slow doors once
#   · a second sweep inside the window asks neither
#   · with the stamp aged past the window, both are asked again
#   · EINDRI_SLOW_SWEEP_SECONDS=0 asks them on every sweep
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/handoff-slow.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

mkdir -p "$TMP/tree/bin/agents" "$TMP/tree/bin/vault" "$TMP/fake" "$TMP/state"
cp "$ROOT/bin/agents/eindri-handoff.sh" "$ROOT/bin/agents/eindri-wake-lib.sh" "$TMP/tree/bin/agents/"
cp "$ROOT/bin/vault/hoard-lib.sh" "$TMP/tree/bin/vault/"
for d in eindri-liveness pr-seal; do
  printf '#!/bin/sh\necho call >>"%s/%s.calls"\nexit 0\n' "$TMP" "$d" >"$TMP/tree/bin/agents/$d.sh"
  chmod +x "$TMP/tree/bin/agents/$d.sh"
done
printf '#!/bin/sh\necho '"'"'{"result":{"agents":[]}}'"'"'\n' >"$TMP/fake/herdr"; chmod +x "$TMP/fake/herdr"

sweep() {
  env PATH="$TMP/fake:$PATH" YMIR_HOME="$TMP/home" YMIR_STATE_DIR="$TMP/state" BROKK_STATE_OVERRIDE="$TMP/state" "$@" \
    bash "$TMP/tree/bin/agents/eindri-handoff.sh" sweep >/dev/null 2>&1
}
n() { wc -l <"$TMP/$1.calls" 2>/dev/null | tr -d ' ' || echo 0; }

sweep
[ "$(n eindri-liveness)" = 1 ] && [ "$(n pr-seal)" = 1 ] && ok "the first sweep asked both slow doors once" \
  || bad "first sweep: liveness $(n eindri-liveness), seal $(n pr-seal)"
sweep; sweep
[ "$(n eindri-liveness)" = 1 ] && [ "$(n pr-seal)" = 1 ] && ok "two more sweeps inside the minute asked neither" \
  || bad "inside the window: liveness $(n eindri-liveness), seal $(n pr-seal)"
stamp="$(find "$TMP/state" -name .handoff-slow.stamp | head -1)"
[ -n "$stamp" ] && echo $(( $(date +%s) - 120 )) >"$stamp"
sweep
[ "$(n eindri-liveness)" = 2 ] && [ "$(n pr-seal)" = 2 ] && ok "past the window both were asked again" \
  || bad "past the window: liveness $(n eindri-liveness), seal $(n pr-seal)"
sweep EINDRI_SLOW_SWEEP_SECONDS=0; sweep EINDRI_SLOW_SWEEP_SECONDS=0
[ "$(n eindri-liveness)" = 4 ] && [ "$(n pr-seal)" = 4 ] && ok "EINDRI_SLOW_SWEEP_SECONDS=0 asks on every sweep" \
  || bad "with 0: liveness $(n eindri-liveness), seal $(n pr-seal)"
exit "$fail"
