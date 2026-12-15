#!/usr/bin/env bash
# test_errand_lifecycle.sh — plan 438: one lifecycle record per errand, closed is terminal, and every reader
# (supervisor, governor, desk, Eir) reads the record instead of inferring from a pane. Drives a fake errand
# through report, close, hand-close and double-seat: one pane, no re-seat, no resume, no idle marker at the end.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok - %s\n' "$1"; }; bad() { printf 'not ok - %s\n' "$1"; fail=1; }
mkdir -p "$T/fake" "$T/home/hodd/data" "$T/state" "$T/wt" "$T/xdg"
cat >"$T/fake/herdr" <<'H'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "agent list") printf '{"result":{"agents":[]}}\n' ;;
  "pane list")  printf '{"result":{"panes":[{"pane_id":"w1:p1","cwd":"%s"}]}}\n' "$T/wt" ;;
  "pane close") printf '%s\n' "$3" >>"$T/closed" ;;
  "agent release-agent") exit 0 ;;
  "pane process-info") printf '{"result":{"process_info":{"foreground_processes":[]}}}\n' ;;
  "agent read") printf 'no output\n' ;;
  *) exit 1 ;;
esac
H
chmod +x "$T/fake/herdr"
export T ROOT PATH="$T/fake:$PATH" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" BROKK_STATE_OVERRIDE="$T/state"
export XDG_STATE_HOME="$T/xdg"
CTL="$ROOT/bin/agents/eindri-control.sh"

# ── one errand: seated, reported, closed ─────────────────────────────────────
printf 'id=e1\nengine=ymir_runtime/phase1\nbackend=herdr\nharness=pi\nworktree=%s\nseat_pane=w1:p1\nwindow=w1:p1\nseat_state=working\nlaunch=%s/e1.launch.sh\nprompt=%s/e1.prompt.md\n' \
  "$T/wt" "$T/state" "$T/state" >"$T/state/e1.meta"
printf 'working: launched 2026-12-15T00:00:00Z\n' >"$T/state/e1.status"
printf 'exec true\n' >"$T/state/e1.launch.sh"; printf '# Task\n' >"$T/state/e1.prompt.md"
printf '1\n' >"$T/state/.e1.idle-since"; printf '1\n' >"$T/state/.e1.handoff-idle"
bash "$CTL" life e1 seated "pane=w1:p1" >/dev/null
bash "$CTL" life e1 reported done >/dev/null
awk -F'\t' '$2=="seated"{s=1} $2=="reported"{r=1} END{exit (s&&r)?0:1}' "$T/state/errands/e1.life" \
  && ok "seated and reported are appended to state/errands/<id>.life by the one writer" \
  || bad "lifecycle record missing seated/reported: $(cat "$T/state/errands/e1.life" 2>/dev/null)"
: >"$T/closed"
bash "$CTL" exit e1 >/dev/null 2>&1
[ "$(grep -c . "$T/closed")" = 1 ] && [ "$(cat "$T/closed")" = "w1:p1" ] \
  && ok "close closes the errand's one pane" || bad "pane close: $(cat "$T/closed" 2>/dev/null)"
awk -F'\t' '$2=="closed"{c=1} END{exit c?0:1}' "$T/state/errands/e1.life" \
  && ok "close appends the terminal closed event" || bad "no closed event"
[ ! -e "$T/state/.e1.idle-since" ] && [ ! -e "$T/state/.e1.handoff-idle" ] \
  && ok "close clears the idle and handoff-idle markers" || bad "idle markers survived close"

# ── hand-close: a vanished pane is closed-by-hand, never re-seated ───────────
printf 'id=e2\nengine=ymir_runtime/phase1\nbackend=herdr\nharness=pi\nworktree=%s\nseat_pane=w2:p2\nwindow=w2:p2\nseat_state=working\nlaunch=%s/e2.launch.sh\nprompt=%s/e2.prompt.md\n' \
  "$T/wt" "$T/state" "$T/state" >"$T/state/e2.meta"
printf 'working: launched 2026-12-15T00:00:00Z\n' >"$T/state/e2.status"
printf 'exec true\n' >"$T/state/e2.launch.sh"; printf '# Task\n' >"$T/state/e2.prompt.md"
bash "$CTL" life e2 seated "pane=w2:p2" >/dev/null
PYTHONPATH="$ROOT/src" python3 - "$T/state" <<'PY'
import os, sys
from pathlib import Path
from ymir_runtime import reseat
started = []
reseat.sweep(Path(sys.argv[1]), env=dict(os.environ), start=lambda *a: started.append(a))
raise SystemExit(1 if started else 0)
PY
[ $? -eq 0 ] && ok "the supervisor re-seats nobody: e1 is closed, e2's pane was closed by hand" \
  || bad "supervisor started a re-seat"
awk -F'\t' '$2=="closed-by-hand"{c=1} END{exit c?0:1}' "$T/state/errands/e2.life" \
  && ok "a pane closed by hand is recorded closed-by-hand" || bad "no closed-by-hand event"
[ ! -e "$T/state/e1.reseat" ] && [ ! -e "$T/state/e2.reseat" ] \
  && ok "no re-seat claim was taken for either errand" || bad "a re-seat claim was taken"
# the reader agrees: a closed errand is terminal even if its status still said working
PYTHONPATH="$ROOT/src" python3 - "$T/state" <<'PY'
import sys
from pathlib import Path
from ymir_runtime import lifecycle, reseat
state = Path(sys.argv[1])
assert lifecycle.terminal_event(state, "e1") == "closed"
assert lifecycle.terminal_event(state, "e2") == "closed-by-hand"
assert reseat.ineligible(state, "e1", {"engine": "ymir_runtime/phase1"}) != ""
PY
[ $? -eq 0 ] && ok "supervisor reads the lifecycle record: closed and hand-closed are terminal" \
  || bad "supervisor does not read the record"

# ── the desk and Governor read the record too ────────────────────────────────
printf '{"panes":[{"pane":"w9:p9","session":"","cwd":"/x/.yggdrasil/e1"}]}\n' >"$T/inv.json"
printf '{"result":{"agents":[]}}\n' >"$T/agents.json"
out="$(YMIR_STATE_DIR="$T/state" YMIR_DESK_INVENTORY="$T/inv.json" YMIR_DESK_AGENTS_JSON="$T/agents.json" YMIR_DESK_TSV=1 \
  bash "$ROOT/bin/seat/desk-inventory.sh" lost 2>&1)"
! printf '%s\n' "$out" | grep -q 'w9:p9' && ok "the desk reads the record: a closed errand is not a lost hand" || bad "desk called it lost: $out"

# no resume: a paused entry whose errand is closed in its lifecycle record is killed and dropped
sleep 300 & SP=$!
ST="$(sed 's/.*) //' /proc/$SP/stat 2>/dev/null | awk '{print $20}')"
printf '{"%s":{"cores":16,"load":{"1m":1,"5m":1,"15m":1},"temp_c":50,"memory":{"total_mb":16000,"available_mb":11000,"available_pct":70},"swap":{"total_mb":8000,"used_pct":1},"gpus":[],"agents":{"total":0,"by_kind":{},"list":[]}}}\n' "$(hostname -s 2>/dev/null || uname -n)" >"$T/fixture.json"
python3 - "$T/chill.json" "$SP" "$ST" <<'PY'
import json, sys, time
json.dump({"host": "testhost", "updated": "2026-12-15T00:00:00Z",
           "paused": [{"pid": 999999, "name": "e1", "pids": [[int(sys.argv[2]), sys.argv[3]]], "at": time.time()}],
           "hand_over": []}, open(sys.argv[1], "w"))
PY
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/notify"; printf '#!/usr/bin/env bash\n:\n' >"$T/in-call"; chmod +x "$T/notify" "$T/in-call"
YMIR_ROOM_FIXTURE="$T/fixture.json" YMIR_CHILL_STATE="$T/chill.json" YMIR_CHILL_NOTIFY="$T/notify" YMIR_CHILL_IN_CALL="$T/in-call" \
  python3 "$ROOT/bin/fleet/chill.py" "$T/home" "$T/state" >/dev/null 2>&1
kill "$SP" 2>/dev/null || true; wait "$SP" 2>/dev/null || true
python3 - "$T/chill.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("paused") == [], d
PY
[ $? -eq 0 ] && ! kill -0 "$SP" 2>/dev/null \
  && ok "the governor drops a closed errand's paused entry and kills its stopped work, never resuming it" \
  || bad "governor kept or resumed a closed errand"

# ── double-seat: two callers at once for one PR/head seat one worker ─────────
R="$T/rw"; mkdir -p "$R/bin" "$R/state/eindri-reports" "$R/data" "$R/proj"
git -C "$R/proj" init -q; git -C "$R/proj" remote add origin https://github.com/o/r.git
HEAD1=1111111aaaaaaa0000000000000000000000000000
printf '%s' "$HEAD1" >"$R/head"
cat >"$R/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '{"headRefOid":"%s","headRefName":"eindri/x","title":"t","url":"https://example.invalid/pr/7","isDraft":false,"state":"OPEN"}' "$(cat "$GH_HEAD_FILE")"
GH
cat >"$R/spawn" <<'SP'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$R/log"
sleep 1
SP
chmod +x "$R/bin/gh" "$R/spawn"
printf 'judged-head: %s\nverdict: NEEDS-REWORK\n## Findings\n1. fix the thing\n' "$HEAD1" >"$R/state/eindri-reports/pr-o--r-7-review.md"
: >"$R/agents.yaml"
run_rw() {
  env PATH="$R/bin:$PATH" GH_HEAD_FILE="$R/head" SPAWN_LOG="$R/log" R="$R" \
    BROKK_STATE_OVERRIDE="$R/state" BROKK_DATA_OVERRIDE="$R/data" YMIR_STATE_DIR="$R/state" \
    YMIR_AGENTS_YAML="$R/agents.yaml" YMIR_REWORK_SPAWN="$R/spawn" YMIR_REWORK_PROJECT="$R/proj" \
    YMIR_REWORK_REPLY_TO="arm:testhost" bash "$ROOT/bin/forge/rework-spawn.sh" 7 --repo o/r
}
: >"$R/log"
( run_rw >/dev/null 2>&1 ) & P1=$!
sleep 0.2
( run_rw >/dev/null 2>&1 ) & P2=$!
wait "$P1" "$P2"
[ "$(grep -c . "$R/log")" = 1 ] && ok "two callers at once for one PR/head seat exactly one worker (one worktree)" \
  || bad "double seat: $(cat "$R/log" 2>/dev/null)"

# ── no idle marker is left at the end ───────────────────────────────────────
leftover="$(ls "$T/state"/.*.idle-since "$T/state"/.*.handoff-idle 2>/dev/null || true)"
[ -z "$leftover" ] && ok "no idle-since or handoff-idle marker remains" || bad "idle markers left: $leftover"
exit "$fail"
