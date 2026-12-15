#!/usr/bin/env bash
# test_room_governor.sh — the fleet's room, the governor, the status board and tell-all (plan 419 parts 6-8).
#
# Nothing real is touched: a throwaway home (a bare origin and one clone) carries a fake fleet registry and the
# claims; every machine's measurement is a fixture (YMIR_ROOM_FIXTURE), so no ssh is made; tell-all runs --dry-run
# with a pane fixture, so no agent is told anything.
#
#   · the measurement runs on this machine and says what it measured (cores, load, memory, agents by kind)
#   · a machine with room passes; past its load, heat, memory, swap or worker budget it HOLDS, names each reason
#     and names the fleet machine with the most room; a heavy job is not held by the worker count
#   · a machine nobody measured is "unknown" (exit 4), never "room"
#   · governor start takes the task's claim; a second agent asked for the same task is refused, naming the holder
#   · claim.sh report writes progress, a percentage and a PR; only the holder may report; --done closes it
#   · the board lists every machine's room and every claim with its progress
#   · tell-all lists every herdr pane and Cloudroom thread, hands a machine whose panes cannot be listed to its
#     arm holder, and names a machine that did not answer — nothing is dropped silently
#   · with placing off (YMIR_PLACE=off), eindri-start refuses to seat on a machine the governor holds, and seats nothing
#
# Exit: 0 every case held · 1 a case failed.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ymir-room.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
export HOME_SYNC_TRIES=2 XDG_RUNTIME_DIR="$TMP/run" YMIR_ROOM_HOST=alpha
export XDG_STATE_HOME="$TMP/state" ROOM_HEAT_GAP_S=0
unset ROOM_THREAD_ID HERDR_PANE_ID YMIR_GOVERNOR YMIR_SEAT YMIR_PLACE
mkdir -p "$XDG_RUNTIME_DIR"

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2:-}"; }

# ── a throwaway home with a fleet registry ───────────────────────────────────
git init -q --bare -b main "$TMP/origin.git"
git init -q -b main "$TMP/seed"
mkdir -p "$TMP/seed/hodd/data"
printf 'state/*\n!state/claims/\n*.lock\n' >"$TMP/seed/.gitignore"
cat >"$TMP/seed/hodd/data/fleet.json" <<'EOF'
{"hosts": {
  "alpha": {"roles": ["dev"], "user": "u", "tailnet": "alpha.example", "builders": 2},
  "beta":  {"roles": ["dev"], "user": "u", "tailnet": "beta.example", "builders": 4},
  "gamma": {"roles": ["dev"], "user": "u", "tailnet": "gamma.example", "builders": 2},
  "delta": {"roles": ["dev"], "user": "u", "tailnet": "delta.example"}
}}
EOF
git -C "$TMP/seed" add -A; git -C "$TMP/seed" commit -q -m seed
git -C "$TMP/seed" remote add origin "$TMP/origin.git"; git -C "$TMP/seed" push -q origin main
git clone -q "$TMP/origin.git" "$TMP/home"
export YMIR_HOME="$TMP/home"

# ── fixtures: one measurement per machine ────────────────────────────────────
m() {  # <host> <cores> <load5> <temp> <avail_pct> <swap_pct> <cloudroom> <ymir> <other>
  python3 - "$@" <<'PY'
import json, sys
h, c, l, t, a, s, cr, y, o = sys.argv[1:]
rows = ([{"pid": 100 + i, "harness": "claude", "kind": "cloudroom", "thread": f"thr_{h}{i}", "cwd": "x", "rss_mb": 1}
         for i in range(int(cr))] + [{"pid": 200 + i, "harness": "pi", "kind": "ymir", "thread": None, "cwd": "e", "rss_mb": 1}
         for i in range(int(y))])
print(json.dumps({h: {"host": h, "cores": int(c), "load": {"1m": float(l), "5m": float(l), "15m": float(l)},
  "temp_c": float(t), "memory": {"total_mb": 16000, "available_mb": int(160 * float(a)), "available_pct": float(a)},
  "swap": {"total_mb": 8000, "free_mb": int(80 * (100 - float(s))), "used_pct": float(s)}, "disk": {}, "gpus": [],
  "agents": {"total": int(cr) + int(y) + int(o), "by_kind": {"cloudroom": int(cr), "ymir": int(y), "other": int(o)},
             "list": rows}}}))
PY
}
fixture() {  # <file> <host-json>…  → merge
  python3 -c 'import json,sys; d={}; [d.update(json.loads(x)) for x in sys.argv[2:]]; json.dump(d, open(sys.argv[1], "w"))' "$@"
}
fixture "$TMP/calm.json" "$(m alpha 16 2 60 70 5 1 0 2)" "$(m beta 8 1 55 60 0 1 1 0)" "$(m gamma 8 1 50 80 0 0 0 0)"
fixture "$TMP/hot.json"  "$(m alpha 16 30 95 5 80 3 1 2)" "$(m beta 8 1 55 60 0 1 1 0)" "$(m gamma 8 1 50 80 0 0 0 0)"
fixture "$TMP/full.json" "$(m alpha 16 2 60 70 5 1 1 5)" "$(m beta 8 1 55 60 0 1 1 0)"

ROOM="$ROOT/bin/fleet/room.sh"; GOV="$ROOT/bin/fleet/governor.sh"; CLAIM="$ROOT/bin/agents/claim.sh"

# ── 1. the measurement, on this machine ──────────────────────────────────────
out="$(python3 -I "$ROOT/bin/fleet/room_measure.py")"
if printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["cores"] and d["load"] and d["memory"]["total_mb"] and set(d["agents"]["by_kind"])=={"cloudroom","ymir","other"}'; then
  ok "the measurement says cores, load, memory and the agents by kind"
else bad "measurement shape" "$out"; fi

# ── 1b. how an agent is classified: its own env, its worktree, its executable — never a word in its arguments ──
FAKEPROC="$TMP/proc"; mkdir -p "$FAKEPROC" "$TMP/sys" "$TMP/plain" "$TMP/.yggdrasil/rework-x"
agent() {  # <pid> <comm> <argv0> <cwd> <environ>
  local d="$FAKEPROC/$1"; mkdir -p "$d"
  printf '%s (%s) S 1 %s 0 -1\n' "$1" "$2" "$1" >"$d/stat"
  printf '%s\0--text\0the cloudroom thread brief\0' "$3" >"$d/cmdline"
  printf '%b' "$5" >"$d/environ"
  ln -s "$4" "$d/cwd"
  printf 'VmRSS: 1024 kB\n' >"$d/status"
}
agent 100 pi     /usr/bin/pi            "$TMP/plain"               'HOME=/home/x\0'
agent 101 claude /usr/bin/claude        "$TMP/.yggdrasil/rework-x" 'HOME=/home/x\0'
agent 102 claude /usr/bin/claude        "$TMP/plain"               'ROOM_THREAD_ID=abc\0'
agent 103 pi     /opt/cloudroom/bin/pi  "$TMP/plain"               'HOME=/home/x\0'
out="$(ROOM_PROC="$FAKEPROC" ROOM_SYS="$TMP/sys" python3 -I "$ROOT/bin/fleet/room_measure.py")"
if printf '%s' "$out" | python3 -c '
import json,sys; d=json.load(sys.stdin); k={r["pid"]:r["kind"] for r in d["agents"]["list"]}
assert k[100]=="other", k       # cloudroom only in its arguments (the word in a brief): not a thread
assert k[101]=="ymir", k        # it stands in a Yggdrasil worktree
assert k[102]=="cloudroom", k   # ROOM_THREAD_ID in its environment
assert k[103]=="cloudroom", k   # the executable itself is Cloudroom’s
assert d["agents"]["by_kind"]=={"cloudroom":2,"ymir":1,"other":1}, d["agents"]'; then
  ok "an agent is a Cloudroom thread by its env or executable, a Ymir worker by its worktree, never by a word in its arguments"
else bad "agent classification" "$out"; fi

# ── 2. the governor's verdicts ───────────────────────────────────────────────
out="$(YMIR_ROOM_FIXTURE="$TMP/calm.json" bash "$GOV" check 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a calm machine has room (exit 0)" || bad "calm rc $rc" "$out"

out="$(YMIR_ROOM_FIXTURE="$TMP/hot.json" bash "$GOV" check 2>&1)"; rc=$?
if [ "$rc" = 3 ]; then ok "an overloaded machine holds new workers (exit 3)"; else bad "hot rc $rc" "$out"; fi
for want in "load 30.0 on 16 cores" "CPU at 95 °C" "memory" "swap 80 %"; do
  case "$out" in *"$want"*) ok "the hold names: $want" ;; *) bad "hold reason missing: $want" "$out" ;; esac
done
case "$out" in *"elsewhere,beta,has room (7 free cores)"*|*"elsewhere,gamma,has room (7 free cores)"*) ok "it names a machine with room" ;;
  *) bad "elsewhere" "$out" ;; esac
case "$out" in *delta*) bad "a machine with no budget is not in the fleet" "$out" ;; *) ok "a machine with no budget is not part of the fleet" ;; esac

# one machine's reading with a few fields changed: <host> <cores> <load5> [<python statement on the card d>]
r() { python3 -c 'import json,sys; d=json.loads(sys.argv[1]); d=d[sys.argv[2]]; exec(sys.argv[3]); print(json.dumps({sys.argv[2]: d}))' \
        "$(m "$1" "$2" "$3" 60 70 5 1 0 0)" "$1" "${4:-pass}"; }
gov() { YMIR_ROOM_FIXTURE="$1" bash "$GOV" check "${@:2}" 2>&1; }

fixture "$TMP/many.json" "$(m alpha 16 5.9 60 70 5 6 9 1)"
out="$(gov "$TMP/many.json")"; rc=$?
[ "$rc" = 0 ] && ok "a machine with many workers and a low load has ROOM (15 workers, load 5.9 on 16)" || bad "many workers" "$rc $out"

fixture "$TMP/gpuhot.json" "$(r alpha 16 2 'd["gpus"]=[{"temp_c":92,"mem_used_mb":100,"mem_total_mb":5000}]')"
out="$(gov "$TMP/gpuhot.json")"; rc=$?
[ "$rc" = 3 ] && case "$out" in *"GPU at 92 °C"*) true ;; *) false ;; esac && ok "a hot machine holds (the GPU too)" || bad "gpu hot" "$rc $out"

# swap is pressure only with little memory available, or with pages moving (plan 419)
# <total MB> <available MB> <swap used %> [<pages in/s>] → a fixture for alpha
sw() { r alpha 16 2 "d['memory']={'total_mb':$1,'available_mb':$2,'available_pct':round(100*$2/$1,1)}; d['swap']={'total_mb':8192,'used_pct':$3,'in_pages_s':${4:-0},'out_pages_s':0}"; }
fixture "$TMP/idle.json" "$(sw 188416 121344 90)"     # a big dev machine: 118 GB available, idle pages in swap
out="$(gov "$TMP/idle.json")"; lrc=$?; out2="$(gov "$TMP/idle.json" --heavy)"; rc=$?
[ "$lrc" = 0 ] && [ "$rc" = 0 ] && ok "a full but idle swap with 118 GB available is ROOM, for a heavy job too" || bad "idle swap" "$lrc $rc $out $out2"
fixture "$TMP/small.json" "$(sw 11869 2400 79)"       # the heart under pressure: 11 GB, 2.3 GB available
out="$(gov "$TMP/small.json" --heavy)"; rc=$?
[ "$rc" = 3 ] && case "$out" in *"swap 79 % full and memory 2.3 GB free"*) true ;; *) false ;; esac \
  && ok "a small machine with little memory left and swap in use holds" || bad "small swap" "$rc $out"
fixture "$TMP/moving.json" "$(sw 188416 121344 90 900)"
out="$(gov "$TMP/moving.json")"; rc=$?
[ "$rc" = 3 ] && case "$out" in *"swapping 900 pages/s"*) true ;; *) false ;; esac \
  && ok "a full swap with pages moving holds, however much memory is available" || bad "active swap" "$rc $out"
fixture "$TMP/trickle.json" "$(sw 188416 121344 90 12)"
out="$(gov "$TMP/trickle.json")"; rc=$?
[ "$rc" = 0 ] && ok "a trickle of swap-in is not pressure" || bad "trickle" "$rc $out"
out="$(cd "$ROOT" && python3 -c '
import sys; sys.path.insert(0, "bin/fleet"); import room, room_measure as m
print(m.swap_rates((10, 20), (510, 20), 2.0), m.swap_rates(None, (1, 1), 1.0))
big = {"cores":16,"memory":{"total_mb":188416,"available_mb":121344,"available_pct":64.4},"swap":{"total_mb":8192,"used_pct":90}}
small = {"cores":8,"memory":{"total_mb":11869,"available_mb":2400,"available_pct":20.2},"swap":{"total_mb":4096,"used_pct":79}}
print(room.strain(big, {})[0], room.strain(small, {})[0])' 2>&1)"
[ "$out" = "{'in_pages_s': 250.0, 'out_pages_s': 0.0} {}
[] ['swap 79 % full and memory 2.3 GB free']" ] \
  && ok "the swap rate is pages a second, unread is not zero, and the chill pauses by the same rule" || bad "rates and strain" "$out"

fixture "$TMP/busy.json" "$(r alpha 16 13)"
out="$(gov "$TMP/busy.json")"; lrc=$?
out2="$(gov "$TMP/busy.json" --heavy)"; rc=$?
[ "$lrc" = 0 ] && [ "$rc" = 3 ] && ok "a heavy job is refused where a light worker is allowed (3 free cores of 16)" || bad "heavy lane" "$lrc $rc $out $out2"

fixture "$TMP/vram.json" "$(r alpha 16 2 'd["gpus"]=[{"temp_c":50,"mem_used_mb":4800,"mem_total_mb":5000}]')"
out="$(gov "$TMP/vram.json")"; lrc=$?
out2="$(gov "$TMP/vram.json" --heavy)"; rc=$?
[ "$lrc" = 0 ] && [ "$rc" = 3 ] && ok "full GPU memory holds a heavy job (a model load), not a light worker" || bad "gpu memory" "$lrc $rc $out2"

# ── 2b. the chill: real processes stand in for workers (a shell that is the harness, a sleep that is its work) ──
export YMIR_CHILL_STATE="$TMP/chill.json" RODD_ARM_LEASE="$TMP/arm.lease"
printf '#!/bin/sh\necho "$@" >>"%s/told"\n' "$TMP" >"$TMP/notify.sh"
printf '#!/bin/sh\ncat "%s/call" 2>/dev/null\n' "$TMP" >"$TMP/in-call.sh"
export YMIR_CHILL_NOTIFY="$TMP/notify.sh" YMIR_CHILL_IN_CALL="$TMP/in-call.sh"
WPIDS=()
worker() {  # → sets H (harness pid) and W (its work's pid)
  # the stand-in harness outlives its work, as a harness does: it is not gone when its child is killed
  bash -c 'sleep 300 & echo $! >"$1"; wait; exec sleep 300' _ "$TMP/kid" & H=$!
  for _ in $(seq 50); do [ -s "$TMP/kid" ] && break; sleep 0.1; done
  W="$(cat "$TMP/kid")"; rm -f "$TMP/kid"; WPIDS+=("$W" "$H")
}
trap 'kill -CONT "${WPIDS[@]}" 2>/dev/null; kill "${WPIDS[@]}" 2>/dev/null; rm -rf "$TMP"' EXIT
state_of() { sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | cut -c1; }
start_of() { sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | awk '{print $20}'; }
reading() {  # <file> <temp> <pid:kind:heavy>…
  local f="$1" t="$2"; shift 2; local rows="" x p
  for x in "$@"; do IFS=: read -r p kind hv <<<"$x"
    rows+="{\"pid\":$p,\"kind\":\"$kind\",\"heavy\":$hv,\"cwd\":\"w$p\",\"thread\":null,\"start\":$(start_of "$p")},"; done
  fixture "$f" "{\"alpha\":{\"cores\":16,\"load\":{\"1m\":2,\"5m\":2},\"temp_c\":$t,\"memory\":{\"total_mb\":16000,\"available_mb\":11000,\"available_pct\":70},\"swap\":{\"total_mb\":8000,\"used_pct\":1},\"gpus\":[],\"agents\":{\"total\":$#,\"by_kind\":{},\"list\":[${rows%,}]}}}"
}
chill() { YMIR_ROOM_FIXTURE="$1" bash "$GOV" chill 2>&1; }

worker; OH=$H; OW=$W; sleep 0.2
worker; YH=$H; YW=$W; sleep 0.2
worker; XH=$H; XW=$W          # the youngest of all, not heavy
worker; PH=$H; PW=$W          # a person's own session: heavy, never counted a worker
reading "$TMP/c-hot.json"  95 "$OH:ymir:true" "$YH:cloudroom:true" "$XH:ymir:false" "$PH:other:true"
reading "$TMP/c-cool.json" 60 "$OH:ymir:true" "$YH:cloudroom:true" "$XH:ymir:false" "$PH:other:true"
out="$(chill "$TMP/c-hot.json")"
[ "$(state_of "$YW")" = T ] && [ "$(state_of "$YH")" != T ] && [ "$(state_of "$OW")" != T ] && [ "$(state_of "$XW")" != T ] && [ "$(state_of "$PW")" != T ] \
  && ok "chill pauses the work of the youngest heavy worker only (a Cloudroom thread), its harness left running" \
  || bad "chill freeze" "$out $(state_of "$YW")$(state_of "$YH")$(state_of "$OW")$(state_of "$PW")"
grep -q "pause.*w$YH (cloudroom): CPU at 95" "$TMP/home/state/governor.log" 2>/dev/null || bash "$GOV" log | grep -q "pause.*w$YH" \
  && grep -q "paused w$YH" "$TMP/told" && ok "the pause is logged and the operator is told who and why" || bad "pause log" "$(bash "$GOV" log)"
board="$(YMIR_ROOM_FIXTURE="$TMP/c-hot.json" bash "$ROOM" board 2>&1)"
case "$board" in *"paused,alpha,w$YH,CPU at 95"*) ok "the board names the paused worker and why" ;; *) bad "board paused" "$board" ;; esac
chill "$TMP/c-cool.json" >/dev/null
[ "$(state_of "$YW")" != T ] && ok "chill resumes it when the machine has cooled" || bad "thaw" "$(state_of "$YW")"

printf 'pid=%s session=%s\n' 999999 "$YH" >"$RODD_ARM_LEASE"
chill "$TMP/c-hot.json" >/dev/null
[ "$(state_of "$YW")" != T ] && [ "$(state_of "$OW")" = T ] \
  && ok "chill never touches the arm holder's session; the next heavy worker is paused" || bad "arm holder" "$(state_of "$YW") $(state_of "$OW")"
YMIR_ROOM_FIXTURE="$TMP/c-hot.json" bash "$GOV" chill thaw >/dev/null 2>&1
[ "$(state_of "$OW")" != T ] && ok "chill thaw resumes everything" || bad "thaw all" "$(state_of "$OW")"
rm -f "$RODD_ARM_LEASE"

echo zoom >"$TMP/call"; : >"$TMP/told"
out="$(chill "$TMP/c-hot.json")"
board="$(YMIR_ROOM_FIXTURE="$TMP/c-hot.json" bash "$ROOM" board 2>&1)"
[ "$(state_of "$YW")" != T ] && case "$board" in *"hand-over,alpha,w$YH,"*"desk call"*) true ;; *) false ;; esac && grep -q "hand over w$YH" "$TMP/told" \
  && ok "during a desk call nothing is paused; the worker to hand over is named on the board" || bad "call" "$out $board"
rm -f "$TMP/call" "$YMIR_CHILL_STATE"

# a closed errand leaves the paused list: what was stopped is killed, never resumed (P-0179)
worker; CH=$H; CW=$W; sleep 0.2
reading "$TMP/c-closed.json" 95 "$CH:ymir:true"
chill "$TMP/c-closed.json" >/dev/null
first="$(state_of "$CW")"
YMIR_ROOM_FIXTURE="$TMP/c-closed.json" bash "$GOV" chill forget "w$CH" >/dev/null 2>&1; sleep 0.2
left="$(state_of "$CW")"
reading "$TMP/c-after.json" 60 "$CH:ymir:true"
out="$(chill "$TMP/c-after.json")"
[ "$first" = T ] && { [ -z "$left" ] || [ "$left" = Z ]; } && ! grep -q "$CH" "$YMIR_CHILL_STATE" \
  && case "$out" in *resume*) false ;; *) true ;; esac \
  && ok "a closed errand leaves the paused list, its stopped work is killed and never resumed" \
  || bad "closed errand" "$first $left $out"
rm -f "$YMIR_CHILL_STATE"

# a closed errand's lifecycle record drops it from the paused list on the next pass, even without forget (P-0179)
worker; LH=$H; LW=$W; sleep 0.2
reading "$TMP/c-life.json" 95 "$LH:ymir:true"
chill "$TMP/c-life.json" >/dev/null
first="$(state_of "$LW")"
mkdir -p "$TMP/home/state/errands"
printf '2026-12-15T00:00:00Z\tclosed\tstopped by the close door\n' >"$TMP/home/state/errands/w$LH.life"
reading "$TMP/c-life-cool.json" 60 "$LH:ymir:true"
out="$(chill "$TMP/c-life-cool.json")"
left="$(state_of "$LW")"
[ "$first" = T ] && { [ -z "$left" ] || [ "$left" = Z ]; } && ! grep -q "$LH" "$YMIR_CHILL_STATE" \
  && case "$out" in *resume*) false ;; *) true ;; esac \
  && ok "a closed errand's lifecycle record removes it from the paused list and its stopped work is killed" \
  || bad "closed life record" "$first $left $out"
rm -f "$TMP/home/state/errands/w$LH.life" "$YMIR_CHILL_STATE"

# the road a real close takes: an errand id and its worktree. The entry is named by the cwd's basename, here a folder
# below the worktree and never the errand id, so only the worktree match can find it. Another errand's entry stays.
mkdir -p "$TMP/.yggdrasil/errand-x/sub" "$TMP/.yggdrasil/errand-x2"
pushd "$TMP/.yggdrasil/errand-x/sub" >/dev/null; worker; popd >/dev/null; EH=$H; EW=$W
pushd "$TMP/.yggdrasil/errand-x2" >/dev/null; worker; popd >/dev/null; NH=$H; NW=$W; sleep 0.2
kill -STOP "$EW" "$NW"
python3 - "$YMIR_CHILL_STATE" "$EH" "$EW" "$(start_of "$EW")" "$NH" "$NW" "$(start_of "$NW")" <<'PY'
import json, sys
f, eh, ew, es, nh, nw, ns = sys.argv[1:]
json.dump({"paused": [{"pid": int(eh), "name": "sub", "pids": [[int(ew), int(es)]]},
                      {"pid": int(nh), "name": "errand-x2", "pids": [[int(nw), int(ns)]]}]}, open(f, "w"))
PY
bash "$GOV" chill forget errand-x "$TMP/.yggdrasil/errand-x" >/dev/null 2>&1; sleep 0.2
left="$(state_of "$EW")"
{ [ -z "$left" ] || [ "$left" = Z ]; } && [ "$(state_of "$NW")" = T ] \
  && python3 -c 'import json,sys; assert [e["name"] for e in json.load(open(sys.argv[1]))["paused"]] == ["errand-x2"]' "$YMIR_CHILL_STATE" \
  && ok "forget with an errand id and its worktree drops that entry and kills its work, and no other errand's" \
  || bad "forget by worktree" "$left $(state_of "$NW") $(cat "$YMIR_CHILL_STATE")"
kill -CONT "$NW"; rm -f "$YMIR_CHILL_STATE"

# memory that pausing cannot free: the pause is still lifted when it is overdue, and not taken back at once
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d["alpha"]["memory"].update(available_mb=800, available_pct=5); json.dump(d, open(sys.argv[2], "w"))' \
  "$TMP/c-cool.json" "$TMP/c-mem.json"
chill "$TMP/c-mem.json" >/dev/null
first="$(state_of "$YW")"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); [e.update(at=e["at"]-1000) for e in d["paused"]]; json.dump(d, open(sys.argv[1], "w"))' "$YMIR_CHILL_STATE"
chill "$TMP/c-mem.json" >/dev/null
second="$(state_of "$YW")"
chill "$TMP/c-mem.json" >/dev/null
[ "$first" = T ] && [ "$second" != T ] && [ "$(state_of "$YW")" != T ] \
  && ok "an overdue pause is lifted while memory stays low, and that worker is not paused again at once" \
  || bad "overdue on low memory" "$first $second $(state_of "$YW")"
YMIR_ROOM_FIXTURE="$TMP/c-mem.json" bash "$GOV" chill thaw >/dev/null 2>&1
rm -f "$YMIR_CHILL_STATE"

fixture "$TMP/none.json" "$(m beta 8 1 55 60 0 1 1 0)"
out="$(YMIR_ROOM_FIXTURE="$TMP/none.json" bash "$GOV" check 2>&1)"; rc=$?
[ "$rc" = 4 ] && ok "a machine nobody measured is unknown (exit 4), never room" || bad "unmeasured rc $rc" "$out"

out="$(YMIR_GOVERNOR=off YMIR_ROOM_FIXTURE="$TMP/hot.json" bash "$GOV" check 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *skipped*) true ;; *) false ;; esac && ok "YMIR_GOVERNOR=off skips, and says so" || bad "off" "$out"

# ── 3. the fleet room names a silent machine ─────────────────────────────────
out="$(YMIR_ROOM_FIXTURE="$TMP/full.json" bash "$ROOM" --fleet 2>&1)"
case "$out" in *"silent,gamma,no answer"*) ok "the fleet room names the machine that did not answer (gamma)" ;; *) bad "silent" "$out" ;; esac

# ── 4. governor start and the claims ─────────────────────────────────────────
out="$(YMIR_ROOM_FIXTURE="$TMP/calm.json" YMIR_SEAT=seat-a bash "$GOV" start task:fix-the-door --task "fix the door" --repo o/r 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "governor start takes the task when the machine has room" || bad "start rc $rc" "$out"
out="$(YMIR_ROOM_FIXTURE="$TMP/calm.json" YMIR_SEAT=seat-b bash "$GOV" start task:Fix-The-Door 2>&1)"; rc=$?
[ "$rc" = 1 ] && case "$out" in *"seat seat-a"*"another agent holds task:"*) true ;; *) false ;; esac \
  && ok "a second agent asked for a held task refuses, naming the holder" || bad "second taker" "$rc $out"
out="$(YMIR_ROOM_FIXTURE="$TMP/hot.json" YMIR_SEAT=seat-c bash "$GOV" start task:other 2>&1)"; rc=$?
[ "$rc" = 3 ] && [ ! -d "$TMP/home/state/claims/task_other"* ] 2>/dev/null && ok "a held machine refuses before any claim is taken" || bad "hot start" "$rc $out"

out="$(YMIR_SEAT=seat-b bash "$CLAIM" report task:fix-the-door --progress "x" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "only the holder may report on its task" || bad "foreign report" "$rc $out"
out="$(YMIR_SEAT=seat-a bash "$CLAIM" report task:fix-the-door --pct 140 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "a percentage past 100 is refused" || bad "pct" "$rc $out"
out="$(YMIR_SEAT=seat-a bash "$CLAIM" report task:fix-the-door --progress "tests written" --pct 40 --waiting "CI" 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *'"held","tests written","40"'*'"shared"'*) true ;; *) false ;; esac \
  && ok "the holder reports progress, a percentage and a wait, shared through the home" || bad "report" "$rc $out"

board="$(YMIR_ROOM_FIXTURE="$TMP/calm.json" bash "$ROOM" board --json)"
if printf '%s' "$board" | python3 -c '
import json,sys; d=json.load(sys.stdin)
c=[x for x in d["claims"] if x["key"]=="task:fix-the-door"][0]
assert c["state"]=="held" and c["progress"]=="tests written" and c["pct"]=="40" and c["waiting"]=="CI" and c["machine"]
assert c["task"]=="fix the door" and c["repo"]=="o/r", c
assert {m["host"] for m in d["machines"]}=={"alpha","beta","gamma"}
assert [m for m in d["machines"] if m["host"]=="beta"][0]["slots_left"]==2'; then
  ok "the board shows every machine's room and the claim with its task, repo, progress and wait"
else bad "board" "$board"; fi

out="$(YMIR_SEAT=seat-a bash "$CLAIM" report task:fix-the-door --pr https://github.com/o/r/pull/7 --done 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *'"done"'*'pull/7'*) true ;; *) false ;; esac && ok "--done closes the task with its PR" || bad "done" "$rc $out"
out="$(YMIR_SEAT=seat-b bash "$CLAIM" take task:fix-the-door 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a finished task is not taken again" || bad "retake done" "$rc $out"

# --done closes a task: or job: key only: a judged PR is reworked again, so closing it would lock the key
bash "$CLAIM" take pr:o/r#7 --role judge --head aaaa111 >/dev/null 2>&1
out="$(bash "$CLAIM" report pr:o/r#7 --role judge --done 2>&1)"; rc=$?
[ "$rc" = 2 ] && case "$out" in *"task: or job: key only"*) true ;; *) false ;; esac \
  && ok "--done is refused on a pr: key, naming task: (a judged PR is reworked again)" || bad "pr --done" "$rc $out"
out="$(bash "$CLAIM" show pr:o/r#7 --role judge 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *held*) true ;; *) false ;; esac \
  && ok "the refused --done left the pr: claim open, not locked done" || bad "pr state after refusal" "$rc $out"
out="$(YMIR_SEAT=seat-z bash "$CLAIM" take pr:o/r#7 --role judge --head bbbb222 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "the next round of the same PR can be taken at a new head" || bad "rework take after refused --done" "$rc $out"

# a claim's stamp is UTC wherever it is read: no hour lost or gained under DST (calendar.timegm, not mktime)
dstz=""
for z in Australia/Sydney America/Santiago Pacific/Auckland; do
  [ "$(TZ="$z" python3 -c 'import time; print(1 if time.localtime().tm_isdst > 0 else 0)' 2>/dev/null)" = 1 ] && { dstz="$z"; break; }
done
cq="$TMP/home/state/claims/task_tz-check/coder"; mkdir -p "$(dirname "$cq")"
stamp="$(date -u -d "@$(( $(date +%s) - 600 ))" +%Y-%m-%dT%H:%M:%SZ)"
printf 'key=task:tz-check\nrole=coder\nstate=held\nseat=seat-a\nmachine=alpha\nstarted=%s\nheartbeat=%s\nupdated=%s\n' \
  "$stamp" "$stamp" "$stamp" >"$cq"
out="$(TZ="${dstz:-UTC}" YMIR_ROOM_FIXTURE="$TMP/calm.json" bash "$ROOM" board --json)"
if [ -z "$dstz" ]; then
  ok "no zone is in DST on this date, so the DST reading was not exercised (calendar.timegm reads no zone)"
elif printf '%s' "$out" | python3 -c '
import json,sys; d=json.load(sys.stdin)
c=[x for x in d["claims"] if x["key"]=="task:tz-check"][0]
assert c["state"]=="held", c
assert 540 <= c["age_s"] <= 660, c["age_s"]'; then
  ok "a claim's UTC stamp reads the same under DST ($dstz): held, ten minutes old — no hour lost"
else bad "DST stamp" "$out"; fi

# ── 5. tell-all, dry-run ─────────────────────────────────────────────────────
printf '{"alpha":["w1:p1","w1:p2"],"beta":"herdr is not installed"}' >"$TMP/panes.json"
out="$(TELL_ALL_PANES_FIXTURE="$TMP/panes.json" YMIR_ROOM_FIXTURE="$TMP/full.json" bash "$ROOT/bin/fleet/tell-all.sh" --dry-run --json pause 2>&1)"; rc=$?
if printf '%s' "$out" | python3 -c '
import json,sys; d=json.load(sys.stdin); t=d["targets"]
k=lambda m,kind: [x for x in t if x["machine"]==m and x["kind"]==kind]
assert len(k("alpha","herdr"))==2 and k("alpha","herdr")[0]["target"]=="w1:p1"
assert len(k("alpha","cloudroom"))==1 and k("beta","cloudroom")[0]["target"]=="thr_beta0"
assert k("beta","arm") and "carry" in (k("beta","arm")[0]["detail"] or "")
g=k("gamma","machine"); assert g and g[0]["result"]=="not sent" and "did not answer" in g[0]["detail"]
assert d["text"].startswith("PAUSE")'; then
  ok "tell-all reaches every pane and Cloudroom thread, hands an unlisted machine to its arm, names a silent one"
else bad "tell-all" "$out"; fi
[ "$rc" = 1 ] && ok "tell-all exits 1 when a target was not told" || bad "tell-all rc" "$rc"
out="$(TELL_ALL_PANES_FIXTURE="$TMP/panes.json" YMIR_ROOM_FIXTURE="$TMP/full.json" bash "$ROOT/bin/fleet/tell-all.sh" --dry-run --machine alpha say 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "say with no words is refused" || bad "say empty" "$rc $out"
out="$(TELL_ALL_PANES_FIXTURE="$TMP/panes.json" YMIR_ROOM_FIXTURE="$TMP/full.json" bash "$ROOT/bin/fleet/tell-all.sh" --dry-run --machine nowhere report 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "a machine outside the fleet is refused by name" || bad "unknown machine" "$rc $out"

# ── 6. eindri-start refuses on a held machine when placing is off ─────────────
# (placing a held errand elsewhere is bin/fleet/tests/test_fleet_placement.sh; here no arm is ever asked.)
# gamma, not beta: the same free cores, but cooler and with more memory free (room.py score()).
proj="$TMP/proj"; git init -q "$proj"; git -C "$proj" commit -q --allow-empty -m init
# This case runs the REAL eindri-start. Stand-ins for the seat tools come first on PATH, so a governor that fails to
# refuse can never seat a real worker (it did: three of them, on a machine at its limit; P-0114).
mkdir -p "$TMP/noseat"
for tool in herdr hdr tmux; do
  printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 1\n' "$tool" "$TMP/seat-calls" >"$TMP/noseat/$tool"; chmod +x "$TMP/noseat/$tool"
done
PATH="$TMP/noseat:$PATH"; unset HDR
out="$(cd "$proj" && YMIR_PLACE=off YMIR_TEST_ROOT="$TMP" YMIR_ROOM_FIXTURE="$TMP/hot.json" YMIR_CLAIMS=off YMIR_ENGINE=off timeout 60 \
       bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane 2>&1)"; rc=$?
if [ "$rc" = 3 ] && case "$out" in *"holds new workers"*"elsewhere,gamma"*|*"elsewhere,gamma"*"holds new workers"*) true ;; *) false ;; esac; then
  ok "eindri-start refuses to seat on a held machine and names the roomiest"
else bad "eindri-start on a held machine" "$rc $(printf '%s' "$out" | tail -5)"; fi
# with the governor off, the seat attempt must land on the stand-ins and nowhere else
: >"$TMP/seat-calls"
(cd "$proj" && YMIR_TEST_ROOT="$TMP" YMIR_GOVERNOR=off YMIR_CLAIMS=off YMIR_ENGINE=off timeout 60 \
  bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane >/dev/null 2>&1)
[ -s "$TMP/seat-calls" ] && ok "a governor that does not refuse reaches only stand-in seat tools" \
  || bad "the seat attempt did not reach the stand-ins" "no call recorded"

# ── 7. a machine row from an older release (no free_cores, no heavy_state) never crashes the pick ─────
out="$(cd "$ROOT" && python3 -c '
import importlib.util,sys
spec=importlib.util.spec_from_file_location("room","bin/fleet/room.py"); m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
doc={"machines":[{"host":"old","state":"room","cores":8},{"host":"new","state":"room","heavy_state":"room","cores":16,"free_cores":8}]}
a=m.best_elsewhere(doc,"me"); b=m.best_elsewhere(doc,"me",heavy=True)
print(a["host"], b["host"])' 2>&1)"; rc=$?
if [ "$rc" = 0 ] && [ "$out" = "new new" ]; then ok "an older release's machine row (no free_cores) is read, never a KeyError"
else bad "an older row crashes best_elsewhere" "$rc $out"; fi


# ── 8. an older release's row ALONE is unknown: never picked as room, and named as not counted ─────
out="$(cd "$ROOT" && python3 -c '
import importlib.util
spec=importlib.util.spec_from_file_location("room","bin/fleet/room.py"); m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
doc={"machines":[{"host":"old","state":"room","cores":8}]}
print(m.best_elsewhere(doc,"me"), m.best_elsewhere(doc,"me",heavy=True), " ".join(m.unmeasured_hosts(doc,"me")))' 2>&1)"; rc=$?
if [ "$rc" = 0 ] && [ "$out" = "None None old" ]; then ok "an older release's row alone is never picked as room, and is named unknown"
else bad "an older row is picked as room" "$rc $out"; fi
# ── 9. a held check keeps its own 'unmeasured' limits; the older-release hosts have their own key ───
fixture "$TMP/noheat.json" "$(r alpha 16 30 'd["temp_c"]=None')" "$(m beta 8 1 55 60 0 1 1 0)"
out="$(gov "$TMP/noheat.json" --json)"; rc=$?
if [ "$rc" = 3 ] && printf '%s' "$out" | python3 -c '
import json,sys; d=json.load(sys.stdin)
assert d["unmeasured"]==["heat"], d["unmeasured"]
assert d["unmeasured_hosts"]==[], d["unmeasured_hosts"]'; then
  ok "a held check still names its own unmeasured limits, and lists older-release hosts apart"
else bad "the host list overwrites the unmeasured limits" "$rc $out"; fi

# ── 10. heat is judged on a window, never on one reading (P-0080) ─────────────
mkdir -p "$TMP/sys/class/hwmon/hwmon0"; echo k10temp >"$TMP/sys/class/hwmon/hwmon0/name"
hot_now() {  # <sensor °C> <earlier sample °C> → the temperature the governor judges
  echo "$(($1 * 1000))" >"$TMP/sys/class/hwmon/hwmon0/temp1_input"
  python3 -c 'import json,sys,time; json.dump([[time.time()-i*5, float(sys.argv[2])] for i in range(1, 9)], open(sys.argv[1], "w"))' "$TMP/heat.json" "$2"
  ROOM_SYS="$TMP/sys" YMIR_HEAT_STATE="$TMP/heat.json" ROOM_SAMPLE_S=0 python3 -I "$ROOT/bin/fleet/room_measure.py" \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print(int(d["temp_c"]), int(d["temp_now_c"]))'
}
out="$(hot_now 96 66)"; [ "$out" = "69 96" ] && ok "a spike among cool samples does not hold (judged 69, read 96)" || bad "spike" "$out"
out="$(hot_now 96 95)"; [ "$out" = "95 96" ] && ok "a sustained hot window holds (judged 95)" || bad "sustained heat" "$out"

printf '\nroom and governor: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
