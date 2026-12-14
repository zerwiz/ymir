#!/usr/bin/env bash
# test_fleet_placement.sh — an errand the governor holds here starts where there is room, by itself (plan 419 part 7).
#
# Nothing real is touched: a throwaway home carries a fake fleet registry and one registered project; every machine's
# measurement is a fixture (YMIR_ROOM_FIXTURE); the ssh write, the arm road, the far eindri-start and the reply are
# stand-ins that record what they were handed (YMIR_PLACE_SHIP, _ARM_SEND, _START, _REPLY). Each machine has its own
# state shelf (YMIR_STATE_DIR), so the far side reads what was written to it.
#
#   · the roomiest machine is chosen by free cores, memory and heat — never by its worker or pane count
#   · a held machine places the errand on the roomiest: the brief lands on that machine's shelf, its arm holder is
#     handed one command, and the errand's record names the machine
#   · a machine whose arm refuses passes it on to the next with room
#   · all held: one line, exit 3, nothing handed, nothing retried
#   · the far side seats it as sent, with the original sender, and passes it on if it holds too (tried excluded)
#   · a report from the far side returns to the sender on the first machine
#   · eindri-start places by itself, carries the caller's flags, leaves no worktree; YMIR_PLACE=off refuses as before
#
# Exit: 0 every case held · 1 a case failed.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ymir-place.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export XDG_RUNTIME_DIR="$TMP/run" YMIR_ROOM_HOST=alpha YMIR_REPLY_HOST=alpha YMIR_REPLY_STATE="$TMP/replies"
unset ROOM_THREAD_ID HERDR_PANE_ID YMIR_GOVERNOR YMIR_SEAT YMIR_PLACE YMIR_PLACE_TRIED YMIR_SENDER
mkdir -p "$XDG_RUNTIME_DIR"
PLACE="$ROOT/bin/agents/eindri-place.sh"; ROOM="$ROOT/bin/fleet/room.sh"

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2:-}"; }

# ── a throwaway home: the fleet and one project ──────────────────────────────
mkdir -p "$TMP/home/hodd/data" "$TMP/home/hodd/identity" "$TMP/home/state"
cat >"$TMP/home/hodd/data/fleet.json" <<'EOF'
{"hosts": {
  "alpha": {"user": "u", "tailnet": "alpha.example", "builders": 2},
  "beta":  {"user": "u", "tailnet": "beta.example", "builders": 4},
  "gamma": {"user": "u", "tailnet": "gamma.example", "builders": 2},
  "delta": {"user": "u", "tailnet": "delta.example", "builders": 2}
}}
EOF
proj="$TMP/proj"; git init -q "$proj"; git -C "$proj" -c user.name=t -c user.email=t@example.org commit -q --allow-empty -m init
cat >"$TMP/home/hodd/identity/projects.yaml" <<YAML
projects:
  - id: planted
    name: Planted
    realm: work
    local_clone: $proj
YAML
export YMIR_HOME="$TMP/home" PROJECTS_YAML="$TMP/home/hodd/identity/projects.yaml"

# ── fixtures ─────────────────────────────────────────────────────────────────
m() {  # <host> <cores> <load5> <temp> <avail_pct> <ymir workers>
  python3 - "$@" <<'PY'
import json, sys
h, c, l, t, a, y = sys.argv[1:]
print(json.dumps({h: {"host": h, "cores": int(c), "load": {"1m": float(l), "5m": float(l), "15m": float(l)},
  "temp_c": float(t), "memory": {"total_mb": 16000, "available_mb": int(160 * float(a)), "available_pct": float(a)},
  "swap": {"total_mb": 8000, "free_mb": 8000, "used_pct": 0.0}, "disk": {}, "gpus": [],
  "agents": {"total": int(y), "by_kind": {"cloudroom": 0, "ymir": int(y), "other": 0}, "list": []}}}))
PY
}
fixture() { python3 -c 'import json,sys; d={}; [d.update(json.loads(x)) for x in sys.argv[2:]]; json.dump(d, open(sys.argv[1], "w"))' "$@"; }
HOT_A="$(m alpha 16 30 95 5 1)"
# beta and gamma have the same free cores; gamma is cooler with more memory free, but runs five workers to beta's none
fixture "$TMP/one.json"  "$HOT_A" "$(m beta 8 1 80 30 0)" "$(m gamma 8 1 50 80 5)" "$(m delta 8 7.5 60 70 0)"
# delta has twice gamma's free cores, a little less memory: cores win
fixture "$TMP/cores.json" "$HOT_A" "$(m beta 8 1 80 30 0)" "$(m gamma 8 1 50 80 5)" "$(m delta 16 1 55 60 0)"
fixture "$TMP/allhot.json" "$HOT_A" "$(m beta 8 30 95 5 0)" "$(m gamma 8 30 95 5 0)" "$(m delta 8 30 95 5 0)"
# the far side holds too: gamma is hot, beta has room (alpha, the origin, is excluded whatever it reads)
fixture "$TMP/farhot.json" "$(m alpha 16 1 40 90 0)" "$(m beta 8 1 50 70 0)" "$(m gamma 8 30 95 5 0)" "$(m delta 8 30 95 5 0)"

# ── stand-ins: the ssh write, the arm road, the far eindri-start, the reply ───
mkdir -p "$TMP/bin"
cat >"$TMP/bin/ship" <<'EOF'
#!/usr/bin/env bash
# <host> <errand>: the brief onto that machine's own shelf, as the ssh write does
mkdir -p "$PLACE_FAR/$1/eindri-placed" && cat >"$PLACE_FAR/$1/eindri-placed/$2.json"
EOF
cat >"$TMP/bin/arm-send" <<'EOF'
#!/usr/bin/env bash
host="$1"; shift
printf '%s\t%s\n' "$host" "$*" >>"$PLACE_ARM_LOG"
rc="$(cat "$PLACE_ARM_RC.$host" 2>/dev/null || echo 0)"; exit "$rc"
EOF
cat >"$TMP/bin/start" <<'EOF'
#!/usr/bin/env bash
{ printf 'tried=%s\n' "${YMIR_PLACE_TRIED:-}"; printf 'from=%s\n' "${YMIR_PLACED_FROM:-}"; for a in "$@"; do printf 'arg=%s\n' "$a"; done; } >"$PLACE_START_LOG"
exit "${PLACE_START_RC:-0}"
EOF
cat >"$TMP/bin/reply" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$PLACE_REPLY_LOG"
EOF
chmod +x "$TMP/bin/"*
export PLACE_FAR="$TMP/far" PLACE_ARM_LOG="$TMP/arm.log" PLACE_ARM_RC="$TMP/arm-rc" PLACE_START_LOG="$TMP/start.log" \
       PLACE_REPLY_LOG="$TMP/reply.log"
export YMIR_PLACE_SHIP="$TMP/bin/ship" YMIR_PLACE_ARM_SEND="$TMP/bin/arm-send" YMIR_PLACE_START="$TMP/bin/start" \
       YMIR_PLACE_REPLY="$TMP/bin/reply"
reset() { rm -rf "$TMP/far" "$TMP/state" "$TMP"/arm.log "$TMP"/arm-rc.* "$TMP/start.log" "$TMP/reply.log"; mkdir -p "$TMP/state"; }
SENDER="agent pi · herdr pane w8:p4 · alpha"

# ── 1. the ranking ───────────────────────────────────────────────────────────
out="$(YMIR_ROOM_FIXTURE="$TMP/one.json" bash "$ROOM" place --json)"; rc=$?
first="$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["machines"][0]["host"])' 2>/dev/null)"
[ "$rc" = 0 ] && [ "$first" = gamma ] \
  && ok "equal free cores: the cooler machine with more memory ranks first, though it runs five workers to none" \
  || bad "rank by memory and heat" "$rc $out"
out="$(YMIR_ROOM_FIXTURE="$TMP/cores.json" bash "$ROOM" place --json)"
first="$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["machines"][0]["host"])' 2>/dev/null)"
[ "$first" = delta ] && ok "twice the free cores outrank a little more memory" || bad "rank by cores" "$out"
out="$(YMIR_ROOM_FIXTURE="$TMP/one.json" bash "$ROOM" place --json)"
printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert "delta" in d["held"] and all(m["host"]!="delta" for m in d["machines"])' 2>/dev/null \
  && ok "a machine with too few free cores is not offered" || bad "held machine offered" "$out"
out="$(YMIR_ROOM_FIXTURE="$TMP/one.json" bash "$ROOM" place --json --exclude gamma)"
first="$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["machines"][0]["host"])' 2>/dev/null)"
[ "$first" = beta ] && ok "--exclude passes over a machine already tried" || bad "exclude" "$out"
out="$(YMIR_ROOM_FIXTURE="$TMP/one.json" bash "$ROOT/bin/fleet/governor.sh" check 2>&1)"; rc=$?
[ "$rc" = 3 ] && case "$out" in *"elsewhere,gamma"*) true ;; *) false ;; esac \
  && ok "the governor names the same roomiest machine" || bad "governor elsewhere" "$rc $out"

# ── 2. a held machine places on the roomiest ─────────────────────────────────
reset
out="$(printf 'write the file and stop' | YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" \
       bash "$PLACE" place errand-one --sender "$SENDER" -- --project planted --role eindri 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *"placed on gamma"*) true ;; *) false ;; esac \
  && ok "placed on gamma, the roomiest" || bad "place" "$rc $out"
brief="$TMP/far/gamma/eindri-placed/errand-one.json"
python3 - "$brief" "$SENDER" <<'PY' 2>/dev/null && ok "the brief lands on gamma's shelf: request, flags, sender and the machines tried" || bad "brief on the far shelf" "$(cat "$brief" 2>&1)"
import json, sys
d = json.load(open(sys.argv[1]))
assert d["request"] == "write the file and stop", d
assert d["args"] == ["--project", "planted", "--role", "eindri"], d["args"]
assert d["sender"] == sys.argv[2] and d["from"] == "alpha" and d["tried"] == ["alpha", "gamma"], d
PY
line="$(cat "$TMP/arm.log" 2>/dev/null)"
case "$line" in gamma$'\t'*"eindri-place.sh take errand-one"*) ok "gamma's arm holder is handed the one command that seats it" ;; *) bad "arm line" "$line" ;; esac
[ "$(YMIR_STATE_DIR="$TMP/state" bash "$PLACE" get errand-one machine)" = gamma ] \
  && [ "$(YMIR_STATE_DIR="$TMP/state" bash "$PLACE" get errand-one state)" = handed ] \
  && ok "the errand's record names the machine it went to" || bad "meta" "$(cat "$TMP/state/eindri-placed/errand-one.meta" 2>&1)"

# ── 3. a machine whose arm refuses passes it on ──────────────────────────────
reset; echo 3 >"$TMP/arm-rc.gamma"
out="$(printf 'write the file and stop' | YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" \
       bash "$PLACE" place errand-two --sender "$SENDER" -- --project planted 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *"placed on beta"*) true ;; *) false ;; esac \
  && [ "$(cut -f1 "$TMP/arm.log" | paste -sd, -)" = "gamma,beta" ] \
  && ok "gamma's arm refused: passed on to beta, the next with room" || bad "pass on" "$rc $out $(cat "$TMP/arm.log")"
case "$(YMIR_STATE_DIR="$TMP/state" bash "$PLACE" get errand-two tried)" in *gamma*beta*) ok "the record lists every machine tried" ;; *) bad "tried" "$(cat "$TMP/state/eindri-placed/errand-two.meta")" ;; esac

# ── 4. all held: it waits, one line, no loop ─────────────────────────────────
reset
out="$(printf 'write the file and stop' | YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/allhot.json" \
       bash "$PLACE" place errand-three --sender "$SENDER" -- --project planted 2>&1)"; rc=$?
[ "$rc" = 3 ] && [ "$(printf '%s\n' "$out" | wc -l)" = 1 ] && case "$out" in *waits*) true ;; *) false ;; esac \
  && ok "every machine held: one line, exit 3 — it waits" || bad "all held" "$rc [$out]"
[ ! -e "$TMP/arm.log" ] && [ ! -d "$TMP/far" ] && ok "all held: no arm was asked, no brief was written" || bad "all held handed" "$(cat "$TMP/arm.log" 2>&1)"
[ "$(YMIR_STATE_DIR="$TMP/state" bash "$PLACE" get errand-three state)" = waiting ] && ok "the waiting errand is recorded as waiting" || bad "waiting meta" ""
reset; echo 3 >"$TMP/arm-rc.gamma"; echo 2 >"$TMP/arm-rc.beta"
out="$(printf 'x y z' | YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" \
       bash "$PLACE" place errand-four --sender "$SENDER" -- --project planted 2>&1)"; rc=$?
[ "$rc" = 3 ] && [ "$(wc -l <"$TMP/arm.log")" = 2 ] && case "$out" in *"every machine with room refused"*gamma*beta*) true ;; *) false ;; esac \
  && ok "every machine with room refused: each asked once, named, exit 3" || bad "all refused" "$rc $out"

# ── 5. the far side seats it, as sent, for the original sender ───────────────
reset
printf 'write the file and stop' | YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" \
  bash "$PLACE" place errand-five --sender "$SENDER" -- --project planted --role eindri --pane >/dev/null 2>&1
out="$(YMIR_ROOM_HOST=gamma YMIR_REPLY_HOST=gamma YMIR_STATE_DIR="$TMP/far/gamma" bash "$PLACE" take errand-five 2>&1)"; rc=$?
if [ "$rc" = 0 ] && python3 - "$TMP/start.log" "$SENDER" <<'PY'
import sys
lines = open(sys.argv[1]).read().splitlines()
args = [l[4:] for l in lines if l.startswith("arg=")]
assert args[0] == "write the file and stop", args
assert args[1:6] == ["--project", "planted", "--role", "eindri", "--pane"], args
assert args[-2:] == ["--sender", sys.argv[2]], args
assert "tried=alpha,gamma" in lines and "from=alpha" in lines, lines
PY
then ok "gamma's take seats it with its own eindri-start: the request, the flags and the original sender"
else bad "take" "$rc $out $(cat "$TMP/start.log" 2>&1)"; fi
case "$(cat "$TMP/reply.log" 2>/dev/null)" in "--to $SENDER placement of errand-five"*"seated on gamma"*) ok "the sender is told where it was seated" ;; *) bad "take reply" "$(cat "$TMP/reply.log" 2>&1)" ;; esac
[ "$(YMIR_STATE_DIR="$TMP/far/gamma" bash "$PLACE" get errand-five state)" = seated ] && ok "gamma records that it seated the errand" || bad "far meta" ""
out="$(YMIR_ROOM_HOST=gamma YMIR_STATE_DIR="$TMP/far/gamma" bash "$PLACE" take no-such-errand 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a take with no brief on this shelf is refused, named" || bad "take missing" "$rc $out"
reset
printf 'x' | YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" bash "$PLACE" place errand-six --sender "$SENDER" -- --project planted >/dev/null 2>&1
out="$(PLACE_START_RC=3 YMIR_ROOM_HOST=gamma YMIR_STATE_DIR="$TMP/far/gamma" bash "$PLACE" take errand-six 2>&1)"; rc=$?
[ "$rc" = 3 ] && case "$(cat "$TMP/reply.log" 2>/dev/null)" in *"errand-six"*waits*) true ;; *) false ;; esac \
  && ok "the far side holds and nothing has room: the sender is told it waits" || bad "far waits" "$rc $(cat "$TMP/reply.log" 2>&1)"

# ── 6. the far side holds too: it passes on, never back ──────────────────────
reset
out="$(printf 'x' | YMIR_ROOM_HOST=gamma YMIR_STATE_DIR="$TMP/far/gamma" YMIR_ROOM_FIXTURE="$TMP/farhot.json" \
       bash "$PLACE" place errand-seven --sender "$SENDER" --tried alpha -- --project planted 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *"placed on beta"*) true ;; *) false ;; esac \
  && ok "held gamma passes it on to beta; alpha, already tried and now cool, is not offered it back" || bad "far pass on" "$rc $out"

# ── 7. a report returns to the sender ────────────────────────────────────────
# the far eindri-start records the sender it was handed; the reply road resolves it to the first machine's pane
far_state="$TMP/replies-gamma"
YMIR_REPLY_STATE="$far_state" YMIR_REPLY_HOST=gamma bash "$ROOT/bin/agents/sender.sh" record errand-five --sender "$SENDER" >/dev/null 2>&1
road="$(YMIR_REPLY_STATE="$far_state" YMIR_REPLY_HOST=gamma bash "$ROOT/bin/agents/reply.sh" --parse "[from $(YMIR_REPLY_STATE="$far_state" bash "$ROOT/bin/agents/sender.sh" get errand-five)] x" | sed -n '2p')"
case "$road" in *'"pane","alpha","w8:p4"'*) ok "on gamma, the worker's report goes to the sender's pane on alpha" ;; *) bad "report road" "$road" ;; esac

# ── 8. eindri-start places by itself ─────────────────────────────────────────
reset
out="$(cd "$proj" && YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" YMIR_CLAIMS=off YMIR_ENGINE=off \
       YMIR_PLACE_TRIED=delta timeout 120 bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane \
       --role eindri --sender "agent tester · herdr pane w1:p1" 2>&1)"; rc=$?
if [ "$rc" = 0 ] && case "$out" in *'"placed"'*'"gamma"'*) true ;; *) false ;; esac; then
  ok "eindri-start on a held machine places the errand on gamma, exit 0"
else bad "eindri-start places" "$rc $(printf '%s' "$out" | tail -6)"; fi
b="$(ls "$TMP/far/gamma/eindri-placed/"*.json 2>/dev/null | head -1)"
python3 - "$b" <<'PY' 2>/dev/null && ok "it carries the project by its registry id, the caller's flags, the tried machines and a sender with its machine" || bad "eindri-start brief" "$(cat "$b" 2>&1)"
import json, sys
d = json.load(open(sys.argv[1]))
a = d["args"]
assert a[:2] == ["--project", "planted"] and "--kind" in a and "--pane" in a and "--role" in a, a
assert d["request"] == "write the file and stop", d["request"]
assert d["sender"] == "agent tester · herdr pane w1:p1 · alpha", d["sender"]
assert d["tried"][:2] == ["alpha", "delta"], d["tried"]
PY
[ "$(git -C "$proj" worktree list | wc -l)" = 1 ] && ok "a held machine made no worktree before placing" || bad "worktree left" "$(git -C "$proj" worktree list)"
reset
out="$(cd "$proj" && YMIR_PLACE=off YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" YMIR_CLAIMS=off YMIR_ENGINE=off \
       timeout 120 bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane 2>&1)"; rc=$?
[ "$rc" = 3 ] && [ ! -e "$TMP/arm.log" ] && case "$out" in *"holds new workers"*) true ;; *) false ;; esac \
  && ok "YMIR_PLACE=off refuses as before and hands nothing" || bad "place off" "$rc $(printf '%s' "$out" | tail -3)"
reset
out="$(cd "$proj" && YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/allhot.json" YMIR_CLAIMS=off YMIR_ENGINE=off \
       timeout 120 bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane 2>&1)"; rc=$?
[ "$rc" = 3 ] && [ ! -e "$TMP/arm.log" ] && [ "$(printf '%s\n' "$out" | grep -c 'waits')" = 1 ] \
  && ok "eindri-start with the whole fleet held: exit 3, one waiting line, nothing handed" || bad "eindri-start all held" "$rc $(printf '%s' "$out" | tail -4)"

# ── 9. a request that is a file ships its text ───────────────────────────────
reset
printf -- '---\nkind: scout\n---\n# Task\nread the gate and report\n' >"$TMP/brief.md"
out="$(cd "$proj" && YMIR_STATE_DIR="$TMP/state" YMIR_ROOM_FIXTURE="$TMP/one.json" YMIR_CLAIMS=off YMIR_ENGINE=off \
       timeout 120 bash "$ROOT/bin/agents/eindri-start.sh" "$TMP/brief.md" --kind pi --pane \
       --sender "agent tester · herdr pane w1:p1" 2>&1)"; rc=$?
b="$(ls "$TMP/far/gamma/eindri-placed/"*.json 2>/dev/null | head -1)"
[ "$rc" = 0 ] && python3 - "$b" "$TMP/brief.md" <<'PY' 2>/dev/null && ok "a path request is shipped as the brief's text, not the path" || bad "path request" "$rc $(cat "$b" 2>&1)"
import json, sys
assert json.load(open(sys.argv[1]))["request"] == open(sys.argv[2]).read().rstrip("\n")
PY
e="$(basename "$b" .json)"
out="$(YMIR_ROOM_HOST=gamma YMIR_STATE_DIR="$TMP/far/gamma" bash "$PLACE" take "$e" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(sed -n '3,4p' "$TMP/start.log" | paste -sd'|' -)" = 'arg=|---' ] \
  && ok "a brief that opens with a dash reaches the far eindri-start as a request, not a flag" || bad "dash brief" "$rc $(head -5 "$TMP/start.log" 2>&1)"

# ── 10. dispatch's scout road says placed, not seated ────────────────────────
reset; mkdir -p "$TMP/data"
out="$(cd "$proj" && BROKK_DATA_OVERRIDE="$TMP/data" BROKK_STATE_OVERRIDE="$TMP/state" YMIR_STATE_DIR="$TMP/state" \
       YMIR_ROOM_FIXTURE="$TMP/one.json" YMIR_CLAIMS=off YMIR_ENGINE=off YMIR_REPLY_TO_OPTIONAL=1 \
       timeout 120 bash "$ROOT/bin/agents/eindri-dispatch.sh" new scout-far "$proj" --scout --title "read the gate" \
       --done "a report" --no-seat --no-skill 2>&1)"; rc=$?
: >"$TMP/state/scout-far.review"   # the arm dispatch started retires on a verdict
p="$(sed -n 's/^pid=//p' "$TMP/state/scout-far.arm" 2>/dev/null)"; [ -z "$p" ] || kill "$p" 2>/dev/null
case "$out" in *"seated scout-far"*) bad "dispatch placed" "says seated: $out" ;;
  *"placed scout-far on gamma"*) ok "dispatch --scout on a held machine says placed on gamma, not seated" ;;
  *) bad "dispatch placed" "$rc $out" ;; esac
b="$(ls "$TMP/far/gamma/eindri-placed/"*.json 2>/dev/null | head -1)"
python3 - "$b" <<'PY' 2>/dev/null && ok "dispatch's brief travels as text, with its mission and its plan" || bad "dispatch brief" "$(cat "$b" 2>&1)"
import json, sys
r = json.load(open(sys.argv[1]))["request"]
assert "read the gate" in r and not r.rstrip().endswith("brief.md")
assert "# Plan — errand scout-far" in r and "placed from another" in r
PY

printf '\nfleet placement: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
