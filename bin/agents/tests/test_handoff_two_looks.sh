#!/usr/bin/env bash
# test_handoff_two_looks.sh — one idle look never makes a worker "finished without a terminal word" (P-0034): a seat
# swept seconds after seating, or between two turns, keeps its record. Fenced: a copy of the sweep, a fake herdr.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0; ok() { printf 'ok    %s\n' "$1"; }; bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
mkdir -p "$TMP/tree/bin/agents" "$TMP/tree/bin/vault" "$TMP/fake" "$TMP/state" "$TMP/wt"
cp "$ROOT/bin/agents/eindri-handoff.sh" "$ROOT/bin/agents/eindri-wake-lib.sh" "$TMP/tree/bin/agents/"
cp "$ROOT/bin/vault/hoard-lib.sh" "$TMP/tree/bin/vault/"
printf '#!/bin/sh\nprintf '\''{"result":{"agents":[{"pane_id":"w1:p1","agent_status":"%%s"}]}}\\n'\'' "$(cat %s/status)"\n' "$TMP" >"$TMP/fake/herdr"
chmod +x "$TMP/fake/herdr"
git -C "$TMP/wt" init -q
printf 'worktree=%s\nwindow=w1:p1\nmode=build\n' "$TMP/wt" >"$TMP/state/e1.meta"
sweep() { env PATH="$TMP/fake:$PATH" YMIR_HOME="$TMP/home" YMIR_STATE_DIR="$TMP/state" BROKK_STATE_OVERRIDE="$TMP/state" \
  EINDRI_HANDOFF_IDLE_SECS="${1:-180}" bash "$TMP/tree/bin/agents/eindri-handoff.sh" sweep >/dev/null 2>&1; }
filed() { [ -f "$TMP/state/eindri-reports/e1.md" ]; }

echo idle >"$TMP/status"; sweep
filed && bad "one idle look filed a report" || ok "one idle look files nothing"
echo working >"$TMP/status"; sweep
[ ! -e "$TMP/state/.e1.handoff-idle" ] && ok "a seat seen working again forgets the idle look" || bad "the idle look stayed"
echo idle >"$TMP/status"; sweep; sweep
filed && bad "two looks a moment apart filed a report" || ok "two looks a moment apart file nothing"
printf '%s\n' "$(($(date +%s) - 200))" >"$TMP/state/.e1.handoff-idle"; sweep
filed && grep -q '^seat_state=done$' "$TMP/state/e1.meta" && [ ! -e "$TMP/state/.e1.handoff-idle" ] \
  && ok "idle across the whole wait is filed once and marked done" || bad "a silent finish was not filed"

# An id is reused (reviews are pr-<owner>--<repo>-<n>-review for every re-judgement): a marker left by the earlier
# seat must not make the next seat's first idle look count as a finish.
printf 'worktree=%s\nwindow=w1:p1\nmode=build\nlaunched=%s\n' "$TMP/wt" "$(date +%s)" >"$TMP/state/e2.meta"
echo idle >"$TMP/status"; sweep
[ ! -f "$TMP/state/eindri-reports/e2.md" ] && [ -e "$TMP/state/.e2.handoff-idle" ] \
  && ok "a fresh seat's first idle look files nothing and stamps the wait" || bad "first idle look on e2"
printf 'seat_state=done\n' >>"$TMP/state/e2.meta"; sweep
[ ! -e "$TMP/state/.e2.handoff-idle" ] && ok "a seat ending with its terminal word forgets the idle look" || bad "the terminal word left the marker"
printf 'worktree=%s\nwindow=w1:p1\nmode=build\nlaunched=%s\n' "$TMP/wt" "$(date +%s)" >"$TMP/state/e2.meta"
echo idle >"$TMP/status"; sweep
[ ! -f "$TMP/state/eindri-reports/e2.md" ] && ok "a re-seated id's first idle look files nothing" || bad "re-seated id was filed on its first idle look"
# A marker older than this seating belongs to an earlier seat of the same id: it is not a second look.
printf '%s\n' "$(($(date +%s) - 200))" >"$TMP/state/.e2.handoff-idle"; sweep
[ ! -f "$TMP/state/eindri-reports/e2.md" ] && [ -e "$TMP/state/.e2.handoff-idle" ] \
  && ok "a marker older than the seating is ignored and the wait starts again" || bad "a stale marker counted as a finish"
exit "$fail"
