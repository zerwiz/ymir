#!/usr/bin/env bash
# test_eindri_revive.sh — a worker pane that closed, or a Claude session restored without its permissions, wakes the
# helm, and the revive door restarts the session with its original flags (fault found 2026-12-04).
# A fake herdr (agent list, pane list, pane process-info, pane run), a fake errand record, a temp state shelf.
set -u
ROOT="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/../../..")"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
T="$(mktemp -d)"; trap 'kill "${PID:-0}" 2>/dev/null; rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state"
export YMIR_STATE_DIR="$T/state" BROKK_STATE_OVERRIDE="$T/state" YMIR_LIVENESS_GRACE_MIN=0
mkdir -p "$T/bin" "$T/state/eindri-briefs" "$HOME"
export PATH="$T/bin:$PATH" RUNLOG="$T/run.log"; : >"$RUNLOG"

# the fake herdr reads what the test sets in $T/world: PANE_LISTED=0|1, AGENT=0|1, CMD=<claude cmdline>, PID=<pid>
cat >"$T/bin/herdr" <<'S'
#!/usr/bin/env bash
. "$WORLD"
case "${1:-} ${2:-}" in
  "agent list") [ "$AGENT" = 1 ] && printf '{"result":{"agents":[{"agent":"claude","pane_id":"w1:p1","agent_status":"idle","cwd":"%s","foreground_cwd":"%s"}]}}\n' "$WT" "$WT" || echo '{"result":{"agents":[]}}' ;;
  "pane list") [ "$PANE_LISTED" = 1 ] && printf '{"result":{"panes":[{"pane_id":"w1:p1","agent_session":{"value":"sess-42"}}]}}\n' || echo '{"result":{"panes":[]}}' ;;
  "pane process-info") [ "$PANE_LISTED" = 1 ] && [ -n "$CMD" ] && python3 -c 'import json,sys; c=sys.argv[1]; print(json.dumps({"result":{"process_info":{"foreground_processes":[{"argv":c.split(),"cmdline":c,"name":"claude","pid":int(sys.argv[2])}]}}}))' "$CMD" "$PID" ;;
  "pane run") printf '%s\t%s\n' "$3" "$4" >>"$RUNLOG" ;;
  *) exit 1 ;;
esac
S
chmod +x "$T/bin/herdr"; export WORLD="$T/world"
WT="$T/wt"; mkdir -p "$WT"
sleep 300 & PID=$!
world() { printf 'PANE_LISTED=%s AGENT=%s CMD=%q PID=%s WT=%s\n' "$1" "$2" "$3" "$PID" "$WT" >"$WORLD"; }
printf 'id=e1\nbackend=herdr\nharness=claude\nwindow=w1:p1\nworktree=%s\nseat_pane=w1:p1\nlaunched=%s\n' "$WT" "$(( $(date +%s) - 3600 ))" >"$T/state/e1.meta"
printf 'working: busy\n' >"$T/state/e1.status"
printf '{}' >"$T/state/eindri-briefs/e1.claude-settings.json"
REV="$ROOT/bin/agents/eindri-revive.sh"; LIVE="$ROOT/bin/agents/eindri-liveness.sh"
GOOD="/x/claude --permission-mode dontAsk --settings $T/state/eindri-briefs/e1.claude-settings.json --model sonnet"
BARE="/x/claude --resume sess-42"

world 1 1 "$GOOD"
out="$(bash "$REV" check e1)"; [ "${out%%$'\t'*}" = ok ] && good "check: a seat with its flags is ok" || bad "ok" "$out"
world 1 1 "$BARE"
out="$(bash "$REV" check e1)"; rc=$?
{ [ "${out%%$'\t'*}" = unpermitted ] && [ "$rc" = 3 ]; } && good "check: a bare claude --resume is unpermitted (exit 3)" || bad "unpermitted" "$out rc=$rc"

# the watcher: an alive agent without permissions wakes the helm once
: >"$T/state/.wake-queue" 2>/dev/null
bash "$LIVE" sweep >"$T/sweep1" 2>&1; rc=$?
grep -q "ALIVE BUT REFUSED EVERY TOOL" "$T/state/.wake-queue" && [ "$rc" = 3 ] && good "sweep: the helm is woken for a revived-without-permissions seat" || bad "noperm wake" "$(cat "$T/sweep1") $(cat "$T/state/.wake-queue" 2>&1)"
bash "$LIVE" sweep >/dev/null 2>&1
[ "$(grep -c "REFUSED EVERY TOOL" "$T/state/.wake-queue")" = 1 ] && good "sweep: the wake is sent once" || bad "wake repeated" "$(cat "$T/state/.wake-queue")"

# the revive: the session is stopped and typed again with its original flags and a continue message
bash "$REV" revive e1 >"$T/revive.out" 2>&1; rc=$?
line="$(cut -f2 "$RUNLOG" | tail -1)"
{ [ "$rc" = 0 ] && grep -q -- "--resume sess-42" <<<"$line" && grep -q -- "--permission-mode dontAsk" <<<"$line" \
  && grep -q -- "--settings $T/state/eindri-briefs/e1.claude-settings.json" <<<"$line" && grep -q "continue" <<<"$line"; } \
  && good "revive: same session, original flags, a continue message" || bad "revive line" "rc=$rc $(cat "$T/revive.out") :: $line"
kill -0 "$PID" 2>/dev/null && bad "revive: the permissionless session was not stopped" || good "revive: the permissionless session was stopped"
sleep 300 & PID=$!

# a closed pane with no terminal word wakes the helm — even when the errand once delivered something else
rm -f "$T/state/.wake-queue"; mkdir -p "$T/state/eindri-done"; echo "x" >"$T/state/eindri-done/e1.md"
world 0 0 ""
bash "$LIVE" sweep >"$T/sweep2" 2>&1; rc=$?
grep -q "seat e1 is DEAD" "$T/state/.wake-queue" 2>/dev/null && [ "$rc" = 3 ] && good "sweep: a closed pane wakes the helm even after an earlier delivery" || bad "dead wake" "$(cat "$T/sweep2") $(cat "$T/state/.wake-queue" 2>&1)"
printf "working: busy\n" >"$T/state/e1.status"
out="$(bash "$REV" revive e1 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && grep -q "pane is gone" <<<"$out"; } && good "revive: a gone pane names the road (a new seat)" || bad "gone" "$out rc=$rc"

# a closed errand is left alone
printf 'done: finished\n' >>"$T/state/e1.status"
out="$(bash "$REV" check e1)"; [ "${out%%$'\t'*}" = skip ] && good "check: a closed errand is skipped" || bad "skip" "$out"

printf '\n%d ok, %d failed\n' "$ok" "$fail"; [ "$fail" = 0 ]
