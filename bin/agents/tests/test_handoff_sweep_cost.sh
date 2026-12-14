#!/usr/bin/env bash
# test_handoff_sweep_cost.sh — the arm's handoff sweep marks a silent seat done once and stays cheap (2026-12-03).
#
# Measured on a dev box: 100 seat metas with no `seat_state=` line were "marked done" by a sed that could not
# apply, so every 5 s arm cycle re-ran `herdr agent list | python3` and a git call for each: ~870 forks a
# second, about one core, all day. Fenced: a copy of the sweep in a temp tree (no liveness or seal door beside
# it), a temp state dir, a fake herdr that counts its calls. Nothing real is read or written.
#
#   · the first sweep asks herdr at most once, however many seats it looks at
#   · every silent seat ends with seat_state=done, the line added where it was missing
#   · the second sweep asks herdr nothing and forks under a small budget
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/handoff-sweep.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

mkdir -p "$TMP/tree/bin/agents" "$TMP/tree/bin/vault" "$TMP/fake" "$TMP/state/eindri-reports" "$TMP/wt"
cp "$ROOT/bin/agents/eindri-handoff.sh" "$ROOT/bin/agents/eindri-wake-lib.sh" "$TMP/tree/bin/agents/"
cp "$ROOT/bin/vault/hoard-lib.sh" "$TMP/tree/bin/vault/"
printf '#!/bin/sh\necho call >>"%s/herdr.calls"\necho '"'"'{"result":{"agents":[]}}'"'"'\n' "$TMP" >"$TMP/fake/herdr"
chmod +x "$TMP/fake/herdr"
git -C "$TMP/wt" init -q 2>/dev/null
for i in $(seq 1 200); do
  printf 'worktree=%s\nwindow=w%s:p1\nmode=build\n' "$TMP/wt" "$i" >"$TMP/state/seat-$i.meta"   # the old shape: no seat_state
  printf '# seat-%s\n' "$i" >"$TMP/state/eindri-reports/seat-$i.md"
done

sweep() {
  env PATH="$TMP/fake:$PATH" YMIR_HOME="$TMP/home" YMIR_STATE_DIR="$TMP/state" BROKK_STATE_OVERRIDE="$TMP/state" EINDRI_HANDOFF_IDLE_SECS=0 \
    bash "$TMP/tree/bin/agents/eindri-handoff.sh" sweep >/dev/null 2>&1
}
forks() { awk '/^processes/{print $2}' /proc/stat 2>/dev/null || echo 0; }

sweep
calls="$(wc -l <"$TMP/herdr.calls" 2>/dev/null || echo 0)"
[ "$calls" -le 1 ] && ok "the first sweep asked herdr $calls time(s) for 200 seats" || bad "herdr was asked $calls times"
done_n="$(grep -l '^seat_state=done$' "$TMP"/state/*.meta | wc -l)"
[ "$done_n" = 200 ] && ok "all 200 silent seats now read seat_state=done" || bad "only $done_n of 200 seats were marked done"

: >"$TMP/herdr.calls"
a="$(forks)"; sweep; b="$(forks)"
calls="$(wc -l <"$TMP/herdr.calls")"
[ "$calls" = 0 ] && ok "the second sweep asked herdr nothing" || bad "the second sweep asked herdr $calls times"
if [ -r /proc/stat ]; then
  # the old sweep spent ~100 forks per seat per cycle (about 21,000 here); the new one is a few dozen,
  # plus whatever else the box forked in the same moment (a busy box adds hundreds), so the budget is a tenth of the old
  [ $((b - a)) -lt 2000 ] && ok "the second sweep forked about $((b - a)) (budget 2,000; the old sweep ~21,000)" || bad "the second sweep forked $((b - a))"
fi
exit "$fail"
