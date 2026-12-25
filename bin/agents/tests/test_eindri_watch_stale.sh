#!/usr/bin/env bash
# test_eindri_watch_stale.sh — the stale per-errand watchers are named, and retired only at the operator's word (plan 384).
# Hermetic: a stand-in runner and when-adapter under BROKK_ROOT_OVERRIDE, a temp state shelf.
# Usage: test_eindri_watch_stale.sh · Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
mkdir -p "$T/root/.agents/backend" "$T/root/RULES" "$T/root/.pi" "$T/state"
cat >"$T/root/.agents/backend/fm-procevent.sh" <<'R'
#!/usr/bin/env bash
[ "$1" = list ] && { echo "SOURCE ADAPTER OWNER PENDING"; for s in when-ended when-ended-silent when-live when-gone when-old; do echo "$s when none 0"; done; }
R
cat >"$T/root/.agents/backend/fm-procevent-when.sh" <<'W'
#!/usr/bin/env bash
[ "$1" = retire ] && echo "$2" >>"$RETIRED"
W
chmod +x "$T/root/.agents/backend/"*.sh
printf 'working: x\ndone: opened PR 1\n' >"$T/state/ended.status"
printf 'working: busy\n' >"$T/state/live.status"
printf 'working: busy\n' >"$T/state/old.status"; touch -d '-10 days' "$T/state/old.status"
W="$ROOT/bin/agents/eindri-watch.sh"
run() { BROKK_ROOT_OVERRIDE="$T/root" YMIR_STATE_DIR="$T/state" RETIRED="$T/retired" bash "$W" "$@" 2>&1; }
echo "test_eindri_watch_stale"
mkdir -p "$T/bin"
cat >"$T/bin/herdr" <<'H'
#!/usr/bin/env bash
if [ "${1:-}" = agent ] && [ "${2:-}" = list ]; then
  printf '{"result":{"agents":[{"pane_id":"w9:p1","name":"eindri:probe-1","agent_status":"working"},{"pane_id":"w9:p2","name":"other","agent_status":"idle"}]}}\n'
fi
H
chmod +x "$T/bin/herdr"
out="$(PATH="$T/bin:$PATH" run arm probe-1)"
printf '%s' "$out" | grep -q '"probe-1","working","when-probe-1"' && ok "the arm state probe parses the herdr status" || bad "arm state probe" "$out"
out="$(run stale)"
printf '%s' "$out" | grep -q '"when-ended","the errand ended (done)"' && printf '%s' "$out" | grep -q '"when-ended-silent","the errand ended (done)"' \
  && ok "a watcher whose errand is done is stale, its silence twin too" || bad "ended" "$out"
printf '%s' "$out" | grep -q '"when-gone","no errand record"' && ok "a watcher with no errand record is stale" || bad "gone" "$out"
printf '%s' "$out" | grep -q '"when-old","no movement for 10 days"' && ok "a record that has not moved for a week is stale" || bad "old" "$out"
printf '%s' "$out" | grep -q 'when-live' && bad "a live errand was called stale" "$out" || ok "a live errand's watcher is kept"
[ ! -e "$T/retired" ] && printf '%s' "$out" | grep -q 'read-only' && ok "the report retires nothing" || bad "read-only"
out="$(run stale --retire)"; [ ! -e "$T/retired" ] && printf '%s' "$out" | grep -q refused \
  && ok "--retire without --yes is refused" || bad "retire without yes" "$out"
run stale --retire --yes >/dev/null
[ "$(sort "$T/retired" 2>/dev/null | tr '\n' ' ')" = "when-ended when-ended-silent when-gone when-old " ] \
  && ok "--retire --yes retires exactly the stale ones" || bad "retired set" "$(cat "$T/retired" 2>/dev/null)"
printf 'test_eindri_watch_stale: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
