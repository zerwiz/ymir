#!/usr/bin/env bash
# test_voice_confirm_hearback.sh — a spoken yes runs what was asked, and Rödd hears the fresh answer.
# Hermetic: a temporary home, this shell as the arm holder, a fake herdr. Nothing real is touched.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
command -v python3 >/dev/null 2>&1 || { printf '1..0 # skip python3 is absent\n'; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state"
STATE="$YMIR_HOME/state"; mkdir -p "$STATE/rodd" "$STATE/voice" "$T/bin"
unset HERDR_PANE_ID HERMES_SESSION_ID YMIR_MSG_FROM YMIR_REPLY_AUTO YMIR_REPLY_STATE YMIR_REPLY_PANE RODD_ROOM_VIA_DOOR
export YMIR_STATE_DIR="$STATE" RODD_ARM_LEASE="$STATE/.arm.lease" VT="$ROOT/bin/voice/voice_tools.py"
export BROKK_WATCH_HEARTBEAT_STALE_SECONDS=600
printf '#!/usr/bin/env bash\nexit 1\n' >"$T/bin/herdr"; chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"
printf 'pid=%s starttime=%s gen=1 mode=test session=none heartbeat=%s state=%s\n' \
  "$$" "$(sed 's/.*) //' "/proc/$$/stat" | awk '{print $20}')" "$(date +%s)" "$STATE" >"$RODD_ARM_LEASE"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; [ -n "${2:-}" ] && printf '     %s\n' "$2" >&2; fail=1; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3" "$1" ;; esac; }
hasnt() { case "$1" in *"$2"*) bad "$3" "$1" ;; *) ok "$3" ;; esac; }
call() {  # <tool> <json args>
  python3 - "$1" "$2" <<'PY'
import asyncio, importlib.util, json, os, sys
spec = importlib.util.spec_from_file_location("voice_tools", os.environ["VT"])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
out = asyncio.run(m._execute(sys.argv[1], json.loads(sys.argv[2])))
print(out.get("output") if isinstance(out, dict) else out)
PY
}

# ── the spoken yes ───────────────────────────────────────────────────────────
M="$T/ran"
out="$(call bash "{\"command\":\"touch $M.a\",\"confirm\":true}")"
has "$out" "nothing was confirmed" "confirm with no question asked is refused"
out="$(call bash "{\"command\":\"touch $M.a\"}")"
has "$out" "wait for a spoken yes" "an unconfirmed command asks first"
out="$(call bash "{\"command\":\"touch $M.a\",\"confirm\":\"False\"}")"
[ ! -e "$M.a" ] && ok "unconfirmed (also the word False) runs nothing" || bad "unconfirmed ran" "$out"
out="$(call bash "{\"command\":\"touch $M.other\",\"confirm\":\"True\"}")"
has "$out" "confirm=true only" "a reworded command is refused and says how to run the asked one"
[ ! -e "$M.other" ] && ok "the reworded command never ran" || bad "the reworded command ran"
out="$(call bash '{"confirm":"True"}')"
[ -e "$M.a" ] && ok "after the yes, confirm alone runs the asked command" || bad "the confirmed command did not run" "$out"
out="$(call bash '{"confirm":true}')"
has "$out" "nothing was confirmed" "one yes runs once"
call bash "{\"command\":\"touch $M.b\"}" >/dev/null
call bash "{\"command\":\"touch  $M.b\",\"confirm\":true}" >/dev/null
[ -e "$M.b" ] && ok "the same command confirmed runs" || bad "the same command did not run"
call bash "{\"command\":\"touch $M.c\"}" >/dev/null
out="$(YMIR_VOICE_CONFIRM_TTL_S=-1 call bash '{"confirm":true}')"
has "$out" "too old" "an old yes does not count"
[ ! -e "$M.c" ] && ok "the expired command never ran" || bad "the expired command ran"

# ── the fresh answer ─────────────────────────────────────────────────────────
old=$(( $(date +%s) - 86400 * 18 ))
printf '{"ts":%s,"from":"holder","text":"the old note"}\n{"ts":%s,"from":"Nanna","text":"hold: the counsellor takes the helm"}\n' \
  "$old" "$(date +%s)" >"$STATE/rodd/room.jsonl"
out="$(call talk_to_arm '{"text":"what is unfinished?"}')"
has "$out" "Handed to the arm" "the question reaches the arm holder"
out="$(call hear_from_arm '{}')"
has "$out" "No answer yet" "old notes and handover notices are not an answer"

# the holder's road: the drain shows the wake and records the debt, the turn-end hook pays it
printf 'w1:pA\n' >"$STATE/.arm.pane"
holder() { env YMIR_REPLY_PANE=w1:pA YMIR_REPLY_ORIGIN="agent the arm holder" bash "$ROOT/bin/agents/reply.sh" "$@"; }
holder --owe <"$STATE/.wake-queue"
# detached from the arm's process tree, as the Stop hook is: the pane is its only proof
printf '{"session":"s","answer":"two errands are still open","messages":[]}' >"$T/turn.json"
env YMIR_REPLY_PANE=w1:pA YMIR_REPLY_ORIGIN="agent the arm holder" bash "$ROOT/bin/agents/reply.sh" --turn-end <"$T/turn.json" >"$T/turn.out" 2>&1
grep -q "two errands are still open" "$STATE/rodd/room.jsonl" && ok "the holder's turn-end answer lands in the room" \
  || bad "the answer never reached the room" "$(cat "$T/turn.out")"
out="$(call hear_from_arm '{}')"
has "$out" "two errands are still open" "Rödd reads the fresh answer"
hasnt "$out" "the old note" "and not the old one"

exit "$fail"
