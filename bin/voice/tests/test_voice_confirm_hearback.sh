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

# ── bash asks every time; a yes covers one command only (the operator, 2026-12-17) ──
call bash "{\"command\":\"echo 1 >>$M.e\",\"errand\":\"tidy the notes\"}" >/dev/null
out="$(call bash '{"confirm":true,"errand":"tidy the notes"}')"
has "$out" "one bash command only" "the yes note says one bash command only"
out="$(call bash "{\"command\":\"echo 2 >>$M.e\",\"errand\":\"tidy the notes\"}")"
has "$out" "wait for a spoken yes" "a follow-on bash command asks again"
[ "$(wc -l <"$M.e")" = 1 ] && ok "the follow-on bash command did not run without a yes" || bad "the follow-on bash ran without a yes" "$out"
out="$(call bash "{\"command\":\"echo 3 >>$M.e\",\"errand\":\"tidy-the-notes\",\"confirm\":true}")"
has "$out" "nothing was confirmed" "confirm with no fresh question does not run a new bash command"
[ "$(wc -l <"$M.e")" = 1 ] && ok "no new bash command ran under the old errand" || bad "a new bash command ran under the old errand" "$out"
out="$(call edit "{\"path\":\"$M.f\",\"content\":\"x\",\"errand\":\"tidy the notes\"}")"
has "$out" "wait for a spoken yes" "another hand does not inherit a bash yes"
[ ! -e "$M.f" ] && ok "edit did not run under the bash errand" || bad "edit ran under the bash errand" "$out"
out="$(call bash "{\"command\":\"touch $M.g\",\"errand\":\"something else\"}")"
has "$out" "wait for a spoken yes" "a new errand asks once"
out="$(call bash "{\"command\":\"touch $M.g\"}")"
has "$out" "wait for a spoken yes" "a call that names no errand asks"
out="$(call bash '{"command":"git push --force","errand":"tidy the notes"}')"
has "$out" "Refused" "a closed door stays closed under a yes"
out="$(YMIR_VOICE_GRANT_TTL_S=-1 call bash "{\"command\":\"touch $M.h\",\"errand\":\"tidy the notes\"}")"
[ ! -e "$M.h" ] && ok "the yes ends with its time window" || bad "an expired yes ran" "$out"

# two confirms at once: held at the lock together, then only one takes the question
call bash "{\"command\":\"echo once >>$M.i\"}" >/dev/null
( flock 9; sleep 3 ) 9>"$STATE/voice/yes.lock" &
sleep 0.3
call bash '{"confirm":true}' >"$T/c1" & call bash '{"confirm":true}' >"$T/c2" &
wait
[ "$(wc -l <"$M.i" 2>/dev/null)" = 1 ] && ok "two confirms at once run the command once" \
  || bad "two confirms did not run exactly once" "$(cat "$T/c1" "$T/c2")"

# a second confirm never runs a step again: stubbed server and seat, the doors' own code
cat >"$T/second.py" <<'PY'
import asyncio, importlib.util, os, sys, types
calls = []
sys.modules["voice_mcp"] = types.SimpleNamespace(call=lambda s, t, a: calls.append((t, a)) or "ok",
                                                  McpError=RuntimeError)
spec = importlib.util.spec_from_file_location("voice_tools", os.environ["VT"])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
seats = []
m._detach = lambda argv, log: seats.append(argv[-1]) or "log"
def run(_hand, **args):
    out = asyncio.run(m._execute(_hand, args))
    return out.get("output") if isinstance(out, dict) else out
def check(good, label, why=""):
    print(("ok - " if good else "not ok - ") + label + ("" if good else f"  {why}"))
for tool, args, errand in (("create_card", {}, "cards"), ("move_card", {"id": 7}, "moves")):
    del calls[:]
    run("mcp", server="board", tool=tool, args=args, errand=errand)
    run("mcp", confirm=True, errand=errand)
    run("mcp", server="board", tool=tool, confirm=True, errand=errand)
    run("mcp", server="board", tool=tool, args=args, confirm=True, errand=errand)
    check(calls == [(tool, args)], f"a second confirm does not call {tool} again", calls)
run("hand_over", agent="sindri", task="mend the door", errand="door")
run("hand_over", confirm=True, errand="door")
run("hand_over", agent="sindri", confirm=True, errand="door")
run("hand_over", agent="sindri", task="mend the door", confirm=True, errand="door")
check(seats == ["mend the door"], "a second confirm seats no second worker", seats)
del calls[:]
run("mcp", server="board", tool="add", args={"n": 1}, errand="two")
run("mcp", confirm=True, errand="two")
run("mcp", server="board", tool="add", args={"n": 2}, confirm=True, errand="two")
run("mcp", server="board", tool="add", args={"n": 2}, confirm=True, errand="two")
check(len(calls) == 2, "two confirm=true follow-ons run once", calls)
run("mcp", server="board", tool="drop", args={"n": 3}, errand="other-name")
m._pending_save("mcp", server="board", tool="drop", args="", errand_yes="two")
run("mcp", confirm=True, errand="two")
del calls[:]
run("mcp", server="board", tool="add", args={"n": 1}, confirm=True, errand="two")
check(calls == [], "a second yes in the errand does not let the first step run again", calls)
PY
out="$(python3 "$T/second.py" 2>&1)"; printf '%s\n' "$out"
case "$out" in *"not ok"*|*Traceback*) fail=1 ;; esac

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

# ── nothing is consumed unspoken ─────────────────────────────────────────────
say_line() { printf '{"ts":%s,"from":"holder","text":"%s"}\n' "$(date +%s)" "$1" >>"$STATE/rodd/room.jsonl"; }
call hear_from_arm '{}' >/dev/null; rm -f "$STATE/voice/unheard.json"
call talk_to_arm '{"text":"first question"}' >/dev/null
say_line "answer one"
python3 - "$STATE/voice" <<'PY'
import json, sys, time
for name in ("arm-asked", "unheard"):   # the first question was asked three minutes ago
    p = f"{sys.argv[1]}/{name}.json"
    t = json.load(open(p)); json.dump({k: v - 180 for k, v in t.items()}, open(p, "w"))
PY
sed -i "\$s/\"ts\":[0-9]*/\"ts\":$(( $(date +%s) - 120 ))/" "$STATE/rodd/room.jsonl"
call talk_to_arm '{"text":"second question"}' >/dev/null
has "$(call hear_from_arm '{}')" "answer one" "an earlier question's answer survives a later question"
call talk_to_arm '{"text":"third question"}' >/dev/null
say_line "part one"; say_line "part two"
has "$(call hear_from_arm '{"count":1}')" "part one" "a count of one speaks the first"
has "$(call hear_from_arm '{"count":1}')" "part two" "and the second is still there"
exit "$fail"
