#!/usr/bin/env bash
# card:
#   id: fleet-view
#   does: what the fleet is doing, in one read: every machine's record, this machine's live workers, every shared job and what is stuck
#   when: what is the fleet doing; which machines can run this; shared job status; what is stuck across machines
#   run: bin/fleet/fleet-view.sh
#   effect: read
#   test: bin/fleet/tests/test_fleet_view.sh
# end card
# fleet-view.sh — the fleet in one read (plan 386, phase 4; the start of Gladsheim).
#
#   fleet-view.sh            four sections: machines · workers here · shared jobs · stuck
#   fleet-view.sh --json     the same, one JSON object
#
# It only reads, through the doors that own each part: bin/fleet/machine-record.sh show (every machine record the home
# carries), herdr (this machine's panes), bin/fleet/job.sh show and stalls. A part whose door does not answer is said
# as `unread`, never left out — an empty section and a dead door must not look the same.
# Exit: 0 always (it is a view), 2 usage.
set -u
HERE="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JSON=0
case "${1-}" in
  "") ;;
  --json) JSON=1 ;;
  -h|--help) sed -n '/^# end card/,/^set -u/p' "$0" | sed '1d;$d; s/^# \{0,1\}//'; exit 0 ;;
  *) printf 'error: unknown option %s\nhelp: bin/fleet/fleet-view.sh [--json]\n' "$1" >&2; exit 2 ;;
esac

part() {  # <label> <command…> — the door's output, or `unread: <why>`
  local label="$1"; shift
  local out rc
  out="$("$@" 2>&1)"; rc=$?
  # a door that answers with its own table (even an empty one, exit 1) has answered
  if [ "$rc" != 0 ] && ! printf '%s' "$out" | head -1 | grep -qE '^[a-z_-]+\[[0-9]+\]'; then
    printf 'unread: %s exited %s — %s\n' "$label" "$rc" "$(printf '%s' "$out" | tail -1 | cut -c1-160)"; return
  fi
  printf '%s\n' "$out"
}
machines="$(part machine-record bash "$HERE/machine-record.sh" show)"
if command -v herdr >/dev/null 2>&1; then
  workers="$(herdr agent list 2>/dev/null | python3 -c '
import json, sys
try:
    agents = json.load(sys.stdin)["result"]["agents"]
except Exception as e:
    print("unread: herdr agent list did not answer as JSON (" + e.__class__.__name__ + ")"); sys.exit(0)
print("workers[%d]{pane,agent,status,title}:" % len(agents))
for a in agents:
    title = (a.get("terminal_title_stripped") or a.get("name") or "").replace(chr(34), chr(39))[:70]
    print("  " + ",".join(json.dumps(str(a.get(k) or "")) for k in ("pane_id", "agent", "agent_status")) + "," + json.dumps(title))
')"
else workers="unread: herdr is not on this machine"; fi
jobs="$(part job.sh bash "$HERE/job.sh" show)"
stuck="$(part job.sh-stalls bash "$HERE/job.sh" stalls)"

if [ "$JSON" = 1 ]; then
  python3 - "$machines" "$workers" "$jobs" "$stuck" <<'PY'
import json, sys
keys = ("machines", "workers_here", "shared_jobs", "stuck")
print(json.dumps({k: v.rstrip("\n").split("\n") if v.strip() else [] for k, v in zip(keys, sys.argv[1:5])}, indent=1))
PY
  exit 0
fi
printf '== MACHINES ==\n%s\n\n== WORKERS ON THIS MACHINE ==\n%s\n\n== SHARED JOBS ==\n%s\n\n== STUCK ==\n%s\n' \
  "${machines:-none}" "${workers:-none}" "${jobs:-none}" "${stuck:-nothing is stuck}"
