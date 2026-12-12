#!/usr/bin/env bash
# test_liveness_sweep_closed.sh — the liveness sweep judges live seats only (2026-12-05).
#
# Measured on a dev box: eindri-liveness.sh walked all 410 records every pass, closed ones included, about
# 4,000 forks a pass, which the process-storm ward read as 2,000 new processes a second. Fenced: a temp state
# dir and a fake herdr; nothing real is read or written.
#
#   · a closed record (done, failed, paused, needs-decision) is not judged and is counted as left alone
#   · an `unproven` record is still judged, as on main (an act that ended without its proof is watched)
#   · a record with no status line is not judged either
#   · a live (working) record still is, and a dead one is still found
#   · a pass over 300 closed records forks under a small budget
#   · archive moves old closed records out and --restore brings one back; a live record never moves
#   · `archive --days` or `--restore` with no value exits 2 at once instead of looping forever
set -u
HERE="${BASH_SOURCE[0]%/*}"
ROOT="$(realpath "$HERE/../../..")"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/liveness-closed.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

mkdir -p "$TMP/state" "$TMP/fake" "$TMP/home"
printf '#!/bin/sh\necho '"'"'{"result":{"agents":[]}}'"'"'\n' >"$TMP/fake/herdr"; chmod +x "$TMP/fake/herdr"
mk() {  # <id> <status line or empty>
  printf 'window=w9:p1\nworktree=%s/wt\nlaunched=1\nbackend=herdr\n' "$TMP" >"$TMP/state/$1.meta"
  [ -n "${2:-}" ] && printf '%s\n' "$2" >"$TMP/state/$1.status"
  return 0
}
for i in $(seq 1 100); do mk "d$i" "done: ok"; mk "f$i" "failed: x"; mk "p$i" "paused: later"; done
mk closed1 "needs-decision: by hand"; mk nostatus ""
mk falsedone1 "false-done: 2026-12-12 21:42 EET — the arm checked the record: reported done with nothing committed"
mk resolved1 "resolved: the question was answered and the errand ended"
mk table1 "merges	0"
mk livedead "working: building"
mk unproven1 "unproven: no evidence"

run() { env PATH="$TMP/fake:$PATH" YMIR_HOME="$TMP/home" YMIR_STATE_DIR="$TMP/state" BROKK_STATE_OVERRIDE="$TMP/state" \
  YMIR_LIVENESS_GRACE_MIN=0 bash "$ROOT/bin/agents/eindri-liveness.sh" "$@" 2>&1; }
forks() { awk '/^processes/{print $2}' /proc/stat 2>/dev/null || echo 0; }

a="$(forks)"; out="$(run check)"; b="$(forks)"
n="$(printf '%s\n' "$out" | grep -c '^  "')"
[ "$n" = 2 ] && ok "only the live and unproven seats are judged ($n rows of 307 records)" || bad "judged $n rows"
printf '%s\n' "$out" | grep -q '"unproven1","DEAD"' && ok "an unproven seat with no agent is still judged and found DEAD" || bad "unproven1 not judged"
printf '%s\n' "$out" | grep -q '"livedead","DEAD"' && ok "the live seat with no agent is still found DEAD" || bad "livedead not found DEAD"
printf '%s\n' "$out" | grep -q '"falsedone1"' && bad "a seat the arm closed as false-done was judged again" || ok "a false-done record is the arm's verdict and is left alone"
printf '%s\n' "$out" | grep -q '"resolved1"' && bad "a resolved record was judged again" || ok "a resolved record — ended for the arm — is left alone by the sweep"
printf '%s\n' "$out" | grep -q '"table1"' && bad "a report table was judged as a seat" || ok "a report table is not a claim, so the warden record is left alone"
out2="$(run check table1)"; rc2=$?
printf '%s\n' "$out2" | grep -q '"table1","SKIP"' && ok "a named report table is SKIPped on the named-id road" || bad "named report table judged: $out2"
[ "$rc2" = 0 ] && ok "naming a report table exits 0, not 3" || bad "naming a report table gave rc=$rc2"
# named ids walk the other road (seats "$@" bypasses closed_claim), so judge() itself must skip it
out1="$(run check falsedone1)"; rc1=$?
printf '%s\n' "$out1" | grep -q '"falsedone1","SKIP"' && ok "a named false-done record is SKIPped, not judged DEAD" || bad "named false-done judged: $out1"
[ "$rc1" = 0 ] && ok "naming a false-done record exits 0, not 3" || bad "naming a false-done record gave rc=$rc1"
printf '%s\n' "$out" | grep -q '305 record(s) left alone' && ok "the header counts the 305 records it left alone" || bad "left-alone count missing"
if [ -r /proc/stat ]; then
  [ $((b - a)) -lt 600 ] && ok "a pass forked about $((b - a)) (budget 600; the old pass ~4 per closed record)" || bad "a pass forked $((b - a))"
fi

# archive
touch -d '40 days ago' "$TMP/state/d1.status" "$TMP/state/livedead.status"
touch -d '40 days ago' "$TMP/state/falsedone1.status" "$TMP/state/falsedone1.meta"
mk waiting "needs-decision: which door"
touch -d '40 days ago' "$TMP/state/waiting.status"
run archive --days 14 >/dev/null
[ -e "$TMP/state/archive/eindri/d1.meta" ] && [ ! -e "$TMP/state/d1.meta" ] && ok "an old closed record moved to the archive" || bad "d1 did not move"
[ -e "$TMP/state/d2.meta" ] && ok "a fresh closed record stayed" || bad "d2 moved"
[ -e "$TMP/state/livedead.meta" ] && ok "an old LIVE record never moves" || bad "a live record moved"
[ -e "$TMP/state/waiting.meta" ] && ok "an old record waiting on an answer stays" || bad "a waiting record moved"
[ -e "$TMP/state/falsedone1.meta" ] && ok "an old false-done record stays: a rework is still owed" || bad "a false-done record was archived"
run archive --restore d1 >/dev/null
for flag in --days --restore; do
  timeout 5 bash -c 'env PATH="$1/fake:$PATH" YMIR_HOME="$1/home" YMIR_STATE_DIR="$1/state" BROKK_STATE_OVERRIDE="$1/state" bash "$2/bin/agents/eindri-liveness.sh" archive "$3"' _ "$TMP" "$ROOT" "$flag" >/dev/null 2>&1
  rc=$?
  [ "$rc" = 2 ] && ok "archive $flag with no value exits 2 at once" || bad "archive $flag with no value gave rc=$rc (124 = hung)"
done
[ -e "$TMP/state/d1.meta" ] && ok "--restore brought it back" || bad "restore failed"
exit "$fail"
