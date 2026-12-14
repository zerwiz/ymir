#!/usr/bin/env bash
# fleet-status.sh — the fleet, in one answer: every machine, the road that reached it, and its state (plan 232 R6,
# plan 253 — "one command, every role: a fleet status that names the road that answered"; built 2026-11-12, plan 275).
#
#   bin/fleet/fleet-status.sh           every machine in the registry, as TOON
#   bin/fleet/fleet-status.sh --json    the same, machine-readable
#   bin/fleet/fleet-status.sh <host>    one machine
#   bin/fleet/fleet-status.sh --last    the last full measurement with its age; probes nothing
#
# The registry is $YMIR_HOME/hodd/data/fleet.json (hosts, roles, tailnet name, ssh user) — never a second table.
# For each machine, read-only, in parallel, each bounded by a time limit:
#   road      local (this machine) · tailnet (ssh user@tailnet-name) · tailnet-userspace (the same, through this
#             machine's userspace daemon, bin/fleet/road-up.sh) · none (and `why` says which kind of none)
#   ymir      the pinned runtime's commit and age, and whether it is a release
#   update    the last line of the nightly update (Gróa's log)
#   load      the 1-minute load and the core count
#   failed    the user units systemd counts as failed
#   voice     whether Rödd's engine answers on :8890
# A row a machine cannot answer is "none", never guessed. A seat with a tailnet name in the registry is a DECLARED
# road: when it answers by none it is an alarm (plan 393 P1, RULES/25). A row with no tailnet name (a placeholder
# such as "localhost" or "unknown") is "none", not probed, and no alarm. A seat the registry marks "intermittent"
# reads "asleep" (with when it was last seen) instead of "none", and is no alarm. A full run writes the measurement to the
# state shelf (fleet-roads.json; YMIR_FLEET_ROADS_FILE), where the session digest reads it.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR   # the one resolver: env, then recorded, then the default
# shellcheck source=road-lib.sh
. "$ROOT/bin/fleet/road-lib.sh"
REG="${YMIR_FLEET_REGISTRY:-$HOME_DIR/hodd/data/fleet.json}"
STATE_DIR=""; hoard_state_dir STATE_DIR 2>/dev/null || true
RECORD="${YMIR_FLEET_ROADS_FILE:-${STATE_DIR:-$HOME_DIR/state}/fleet-roads.json}"
LIMIT="${YMIR_FLEET_STATUS_TIMEOUT:-8}"
JSON=0; ONLY=""; LAST=0
for a in "$@"; do case "$a" in --json) JSON=1 ;; --last) LAST=1 ;; -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; *) ONLY="$a" ;; esac; done
if [ "$LAST" = 1 ]; then
  [ -r "$RECORD" ] || { printf 'fleet-status: no measurement yet — run bin/fleet/fleet-status.sh\n' >&2; exit 1; }
  exec python3 "$ROOT/bin/fleet/roads_record.py" show "$RECORD" ${ONLY:+"$ONLY"}
fi
[ -r "$REG" ] || { printf 'fleet-status: no registry at %s\n' "$REG" >&2; exit 1; }

# the probe each machine runs on itself (read-only; no secret, no write)
PROBE='pin="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
c=$(git -C "$pin" log -1 --format="%h %cr" 2>/dev/null || echo "none")
rel=$([ -L "$pin" ] && echo release || echo checkout)
h=""; . "$pin/bin/vault/hoard-lib.sh" 2>/dev/null && ymir_home_root h
u=$(grep -E "^UPDATED|^GUARD|Model unavailable" "$h/state/groa-agent.log" 2>/dev/null | tail -1 | cut -c1-70); t=$(grep -oE "^── [0-9T:+-]+ tick finished \(rc [0-9]+\)" "$h/state/groa-agent.log" 2>/dev/null | tail -1 | sed -E "s/^── ([0-9-]+)T([0-9:]{5}).*\(rc ([0-9]+)\)/\1 \2 rc \3/"); u="${t:-never} · ${u:-no outcome line}"
l=$(cut -d" " -f1 /proc/loadavg 2>/dev/null); n=$(nproc 2>/dev/null)
f=$(systemctl --user --failed --no-legend 2>/dev/null | wc -l)
v=$(curl -s -o /dev/null -w "%{http_code}" --max-time 2 http://127.0.0.1:8890/docs 2>/dev/null)
printf "%s\t%s\t%s\t%s/%s\t%s\t%s\n" "$c" "$rel" "${u:-no nightly log}" "${l:-?}" "${n:-?}" "$f" "$([ "$v" = 200 ] && echo up || echo down)"'

me="$(road_self)"
KIND="$(road_kind)"
SSH_OPTS=(); road_ssh_opts SSH_OPTS
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
python3 - "$REG" "$ONLY" > "$TMP/hosts" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); only = sys.argv[2]
for name, h in (d.get("hosts") or {}).items():
    if only and name != only: continue
    print("\x1f".join([name, ",".join(h.get("roles") or []), h.get("user") or "", h.get("tailnet") or "",
                    "1" if h.get("intermittent") is True else ""]))
PY
# the separator is \x1f, never a tab: read collapses consecutive tabs, so an EMPTY ssh user would shift the
# tailnet name into its place.
while IFS=$'\x1f' read -r name roles user tail _sleeps; do
  (
    out="$TMP/$name"
    if [ "$name" = "$me" ]; then
      r="$(timeout "$LIMIT" bash -c "$PROBE" 2>/dev/null)" && printf 'local\t\t%s\n' "$r" > "$out" || printf 'none\tthe local probe did not answer\n' > "$out"
    elif [ -z "$tail" ]; then
      printf 'none\tno tailnet name in the registry\n' > "$out"
    elif [ -z "$user" ]; then
      printf 'none\tno ssh user in the registry\n' > "$out"
    else
      r="$(timeout "$LIMIT" "$(road_ssh_bin)" "${SSH_OPTS[@]}" "$user@$tail" "bash -lc '$(printf %s "$PROBE" | sed "s/'/'\\\\''/g")'" </dev/null 2>/dev/null)" \
        && printf '%s\t\t%s\n' "$KIND" "$r" > "$out" || printf 'none\tno answer over ssh in %ss\n' "$LIMIT" > "$out"
    fi
  ) &
done < "$TMP/hosts"
wait

[ -n "$ONLY" ] && RECORD=""   # one machine is not a measurement of the fleet
python3 "$ROOT/bin/fleet/roads_record.py" measured "$TMP" "$JSON" "$me" "$RECORD"
