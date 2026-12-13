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
#   · eindri-start refuses to seat on a machine the governor holds, and seats nothing
#
# Exit: 0 every case held · 1 a case failed.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ymir-room.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
export HOME_SYNC_TRIES=2 XDG_RUNTIME_DIR="$TMP/run" YMIR_ROOM_HOST=alpha
unset ROOM_THREAD_ID HERDR_PANE_ID YMIR_GOVERNOR YMIR_SEAT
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

# ── 2. the governor's verdicts ───────────────────────────────────────────────
out="$(YMIR_ROOM_FIXTURE="$TMP/calm.json" bash "$GOV" check 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a calm machine has room (exit 0)" || bad "calm rc $rc" "$out"

out="$(YMIR_ROOM_FIXTURE="$TMP/hot.json" bash "$GOV" check 2>&1)"; rc=$?
if [ "$rc" = 3 ]; then ok "an overloaded machine holds new workers (exit 3)"; else bad "hot rc $rc" "$out"; fi
for want in "load 30.0 on 16 cores" "CPU at 95 °C" "memory" "swap 80 %" "4 workers running, budget 2"; do
  case "$out" in *"$want"*) ok "the hold names: $want" ;; *) bad "hold reason missing: $want" "$out" ;; esac
done
case "$out" in *"elsewhere,beta,has room (2 slot(s) left)"*) ok "it names the machine with the most room (beta)" ;;
  *) bad "elsewhere" "$out" ;; esac
case "$out" in *delta*) bad "a machine with no budget is not in the fleet" "$out" ;; *) ok "a machine with no budget is not part of the fleet" ;; esac

out="$(YMIR_ROOM_FIXTURE="$TMP/full.json" bash "$GOV" check 2>&1)"; rc=$?
[ "$rc" = 3 ] && case "$out" in *"2 workers running, budget 2"*) true ;; *) false ;; esac \
  && ok "a machine at its worker budget holds (Cloudroom threads counted, a person's own sessions not)" || bad "full" "$rc $out"
out="$(YMIR_ROOM_FIXTURE="$TMP/full.json" bash "$GOV" check --heavy 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a heavy job is judged on the machine's strain, not on the worker count" || bad "heavy on full" "$rc $out"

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

# ── 6. eindri-start refuses on a held machine ────────────────────────────────
proj="$TMP/proj"; git init -q "$proj"; git -C "$proj" commit -q --allow-empty -m init
out="$(cd "$proj" && YMIR_ROOM_FIXTURE="$TMP/hot.json" YMIR_CLAIMS=off YMIR_ENGINE=off timeout 60 \
       bash "$ROOT/bin/agents/eindri-start.sh" "write the file and stop" --kind pi --pane 2>&1)"; rc=$?
if [ "$rc" = 3 ] && case "$out" in *"holds new workers"*"elsewhere,beta"*|*"elsewhere,beta"*"holds new workers"*) true ;; *) false ;; esac; then
  ok "eindri-start refuses to seat on a held machine and names one with room"
else bad "eindri-start on a held machine" "$rc $(printf '%s' "$out" | tail -5)"; fi

printf '\nroom and governor: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
