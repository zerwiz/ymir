#!/usr/bin/env bash
# eindri-place.sh — an errand that cannot start here starts where there is room, by itself (plan 419 part 7).
#
#   eindri-place.sh place <errand> --sender "<origin>" [--tried a,b] [--heavy] -- <eindri-start flags…>  <request on stdin>
#       called by eindri-start when the governor holds this machine. Asks the room (bin/fleet/room.sh place) for
#       every other machine with room, roomiest first (measured free cores, discounted by low memory and heat; never
#       the pane or worker count). For the first: the brief is written onto that machine's state shelf over its road,
#       and its arm holder is handed a seat request (bin/fleet/arm-send.sh) to run with its own eindri-start. A
#       machine that cannot take it (no road, nobody holds its arm, no answer) is passed over for the next.
#       No machine with room: ONE line, exit 3 — the errand waits; nothing loops and nothing retries.
#   eindri-place.sh take <errand>
#       the receiving arm holder's one command: seat the placed errand here with this machine's eindri-start, as
#       its original sender sent it. If this machine holds too, its eindri-start passes it on to the next machine
#       with room (every machine already tried is excluded). The sender is told the outcome in one line.
#   eindri-place.sh list [--json]          the placements this machine sent and received
#   eindri-place.sh get <errand> [<key>]   one placement's record (machine=, state=, tried=, sender=)
#
# THE RECORD. <state>/eindri-placed/<errand>.meta on the placing machine names where the errand went (machine=) and
# every machine tried; <errand>.json on the receiving machine is the brief as sent, and its .meta says it was taken.
# The worker's reports go back to the original sender: the origin travels with the brief and is recorded by the
# receiving eindri-start (bin/agents/sender.sh), and bin/agents/reply.sh carries it across machines.
#
# Env (tests and repair): YMIR_PLACE=off makes eindri-start refuse as before · YMIR_PLACE_SHIP <cmd> replaces the
# ssh write (<cmd> <host> <errand>, brief on stdin) · YMIR_PLACE_ARM_SEND replaces bin/fleet/arm-send.sh ·
# YMIR_PLACE_START replaces bin/agents/eindri-start.sh in `take` · YMIR_PLACE_REPLY replaces bin/agents/reply.sh.
#
# Exit: 0 handed (place) or seated / passed on (take) · 1 failed · 2 usage · 3 no machine has room (it waits).

# card:
#   id: errand-place
#   name: Eindri's road out
#   does: place an errand the governor holds on the fleet machine with the most measured room, through its arm holder
#   when: this machine holds new workers; start the errand elsewhere; place work by core count; fleet capacity scheduler; the governor refused
#   run: bin/agents/eindri-place.sh take <errand>
#   effect: write, network
#   test: bin/fleet/tests/test_fleet_placement.sh
#   reason: the governor named a machine with room and stopped there, so a helm hand-carried every brief over arm-send; eindri-start over ssh cannot seat (no herdr in an ssh shell)
# end card
set -uo pipefail
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$HERE/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR
# the home's state shelf, by the same resolver the ssh write uses on the far side — never a seat's own override
# (BROKK_STATE_OVERRIDE), or an arm holder would look for a brief on a shelf it was never written to
hoard_state_dir STATE
PLACED="$STATE/eindri-placed"
ME="${YMIR_ROOM_HOST:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}"
REG="${YMIR_FLEET_REGISTRY:-$HOME_DIR/hodd/data/fleet.json}"
ARM_SEND="${YMIR_PLACE_ARM_SEND:-$ROOT/bin/fleet/arm-send.sh}"
START="${YMIR_PLACE_START:-$ROOT/bin/agents/eindri-start.sh}"
REPLY="${YMIR_PLACE_REPLY:-$ROOT/bin/agents/reply.sh}"
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
usage() { sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; }
valid_id() { case "${1-}" in ''|-*|.*|*[!A-Za-z0-9._-]*) printf 'eindri-place: not an errand id: "%s"\n' "${1-}" >&2; return 1 ;; esac; }

meta_write() {  # <errand> key=value… — the placement's record, rewritten whole (latest state; history in .log)
  local f="$PLACED/$1.meta"; shift
  mkdir -p "$PLACED" || return 0
  { printf '%s\n' "$@"; printf 'updated=%s\n' "$(now)"; } >"$f.tmp.$$" && mv -f "$f.tmp.$$" "$f"
}
log_line() {  # <errand> <verdict> <detail> — append-only
  mkdir -p "$PLACED" 2>/dev/null || return 0
  printf '%s\t%s\t%s\t%s\t%s\n' "$(now)" "$ME" "$1" "$2" "$3" >>"$PLACED/placements.log" 2>/dev/null || true
}
road_of() {  # <host> → user@tailnet or the ssh name, from the registry
  python3 -I - "$REG" "$1" <<'PY'
import json, sys
try:
    h = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
except (OSError, ValueError):
    h = {}
r = h.get("ssh") or (f"{h['user']}@{h['tailnet']}" if h.get("user") and h.get("tailnet") else "")
print(r)
PY
}
ship() {  # <host> <errand> — the brief on stdin, written onto that machine's state shelf
  if [ -n "${YMIR_PLACE_SHIP:-}" ]; then $YMIR_PLACE_SHIP "$1" "$2"; return; fi
  local r; r="$(road_of "$1")"
  [ -n "$r" ] || { printf 'no road to %s in the registry' "$1" >&2; return 2; }
  # only hoard-lib is needed on the far side, so a machine whose pin predates this script still takes the brief
  local script='d=${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}; [ -f "$d/bin/vault/hoard-lib.sh" ] || d=$HOME/ymir; . "$d/bin/vault/hoard-lib.sh" && hoard_state_dir S && mkdir -p "$S/eindri-placed" && cat >"$S/eindri-placed/'"$2"'.json"'
  timeout 30 ssh -o BatchMode=yes -o ConnectTimeout=6 "$r" "bash -lc $(printf '%q' "$script")"
}

cmd_place() {
  local id="${1-}"; shift || true
  valid_id "$id" || exit 2
  local sender="" tried="" heavy=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --sender) sender="${2-}"; shift 2 ;;
      --tried) tried="${2-}"; shift 2 ;;
      --heavy) heavy=(--heavy); shift ;;
      --) shift; break ;;
      *) printf 'eindri-place: unknown flag %s\n' "$1" >&2; exit 2 ;;
    esac
  done
  local request; request="$(cat)"
  [ -n "$request" ] || { printf 'eindri-place: no request on stdin\n' >&2; exit 2; }
  local exclude; exclude="$(printf '%s,%s' "$ME" "$tried" | tr ',' '\n' | sed '/^$/d' | sort -u | paste -sd, -)"
  local ranked rrc
  ranked="$(bash "$ROOT/bin/fleet/room.sh" place --json --exclude "$exclude" "${heavy[@]}" 2>/dev/null)"; rrc=$?
  local hosts; hosts="$(printf '%s' "$ranked" | python3 -I -c 'import json,sys
try: d=json.load(sys.stdin)
except ValueError: raise SystemExit(0)
for m in d.get("machines") or []: print("%s\t%s\t%s" % (m["host"], m.get("free_cores"), m.get("score")))' 2>/dev/null)"
  if [ -z "$hosts" ]; then
    meta_write "$id" "errand=$id" "direction=sent" "machine=none" "state=waiting" "tried=$exclude" "sender=$sender" \
      "why=no fleet machine has room"
    log_line "$id" waiting "no machine with room (tried $exclude; room exit $rrc)"
    printf 'eindri-place: %s waits — no fleet machine has room now (tried %s); start it again when one cools\n' "$id" "$exclude"
    exit 3
  fi
  local payload refused=() host free sc out rc seen="$exclude"
  while IFS=$'\t' read -r host free sc; do
    [ -n "$host" ] || continue
    seen="$seen,$host"   # every machine asked so far: the far side never offers it back to one that refused
    payload="$(printf '%s' "$request" | python3 -I -c 'import json, sys
a = sys.argv[1:]
print(json.dumps({"errand": a[0], "from": a[1], "sender": a[2], "tried": [h for h in a[3].split(",") if h],
                  "placed_at": a[4], "args": a[5:], "request": sys.stdin.read()}))' \
      "$id" "$ME" "$sender" "$seen" "$(now)" "$@")" || { refused+=("$host: the brief could not be written"); continue; }
    out="$(printf '%s' "$payload" | ship "$host" "$id" 2>&1)"; rc=$?
    if [ "$rc" != 0 ]; then refused+=("$host: the brief did not reach it (${out:0:120})"); log_line "$id" refused "$host ship exit $rc"; continue; fi
    out="$(timeout 120 bash "$ARM_SEND" "$host" "seat request from $ME: errand $id — $ME holds new work and $host has room ($free free cores). Seat it here with one command: cd ~/ymir-runtime && bash bin/agents/eindri-place.sh take $id — its brief waits on your state shelf (eindri-placed/$id.json) and its reports go back to its sender, $sender." </dev/null 2>&1)"; rc=$?
    if [ "$rc" = 0 ]; then
      meta_write "$id" "errand=$id" "direction=sent" "machine=$host" "state=handed" "tried=$seen" \
        "sender=$sender" "free_cores=$free" "score=$sc" "placed_at=$(now)" \
        "why=$ME held new work; $host had the most measured room"
      log_line "$id" handed "$host ($free free cores, score $sc)"
      printf 'eindri-place: %s placed on %s (%s free cores, score %s) — handed to its arm holder, delivered when it answers; reports go to %s\n' \
        "$id" "$host" "$free" "$sc" "${sender:-the arm holder}"
      exit 0
    fi
    refused+=("$host: its arm did not take it (arm-send exit $rc: $(printf '%s' "$out" | tail -1 | cut -c1-100))")
    log_line "$id" refused "$host arm-send exit $rc"
  done <<<"$hosts"
  meta_write "$id" "errand=$id" "direction=sent" "machine=none" "state=waiting" "tried=$seen" "sender=$sender" \
    "why=every machine with room refused: $(printf '%s; ' "${refused[@]}")"
  printf 'eindri-place: %s waits — every machine with room refused it: %s\n' "$id" "$(printf '%s; ' "${refused[@]}" | sed 's/; $//')"
  exit 3
}

cmd_take() {
  local id="${1-}"
  valid_id "$id" || exit 2
  local f="$PLACED/$id.json"
  [ -f "$f" ] || { printf 'eindri-place: no placed brief %s on this machine (%s)\n' "$id" "$f" >&2; exit 1; }
  local fields; fields="$(python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1]))
print(d.get("from","")); print(d.get("sender","")); print(",".join(d.get("tried") or []))' "$f")" \
    || { printf 'eindri-place: the placed brief %s cannot be read\n' "$f" >&2; exit 1; }
  local from sender tried
  { read -r from; read -r sender; read -r tried; } <<<"$fields"
  local args=() a
  while IFS= read -r -d '' a; do args+=("$a"); done < <(python3 -I -c 'import json,sys
for a in json.load(open(sys.argv[1])).get("args") or []: sys.stdout.write(a + "\0")' "$f")
  local request; request="$(python3 -I -c 'import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))["request"])' "$f")"
  # a brief that opens with "-" (front matter, a list) would read as a flag
  case "$request" in -*) request=$'\n'"$request" ;; esac
  case ",$tried," in *",$ME,"*) ;; *) tried="${tried:+$tried,}$ME" ;; esac
  local out rc=0
  out="$(YMIR_PLACE_TRIED="$tried" YMIR_PLACED_FROM="$from" bash "$START" "$request" "${args[@]}" ${sender:+--sender "$sender"} </dev/null 2>&1)" || rc=$?
  printf '%s\n' "$out"
  local state verdict
  case "$rc" in
    0) case "$out" in *"eindri-place: "*" placed on "*) state=passed-on; verdict="$(printf '%s' "$out" | grep -o 'placed on [^ ]*' | tail -1)" ;;
                      *) state=seated; verdict="seated on $ME" ;; esac ;;
    3) state=waiting; verdict="waits: $ME holds and no other machine has room" ;;
    *) state=failed; verdict="failed on $ME (eindri-start exit $rc): $(printf '%s' "$out" | grep -m1 '^error:' | cut -c1-160)" ;;
  esac
  meta_write "$id" "errand=$id" "direction=received" "from=$from" "machine=$ME" "state=$state" "tried=$tried" \
    "sender=$sender" "start_exit=$rc"
  log_line "$id" "$state" "$verdict"
  # the sender hears the outcome in one line; a seated worker answers them itself when it finishes
  [ -n "$sender" ] && timeout 120 bash "$REPLY" --to "$sender" \
    "placement of $id (sent from $from): $verdict" >/dev/null 2>&1 || true
  return "$rc"
}

cmd_list() {
  [ -d "$PLACED" ] || { [ "${1-}" = --json ] && echo '[]' || echo "eindri-place: nothing placed from or to this machine"; return 0; }
  python3 -I - "$PLACED" "${1-}" <<'PY'
import glob, json, os, sys
rows = []
for f in sorted(glob.glob(os.path.join(sys.argv[1], "*.meta"))):
    kv = {}
    for line in open(f, errors="replace"):
        k, s, v = line.rstrip("\n").partition("=")
        if s:
            kv[k] = v
    rows.append(kv)
if sys.argv[2] == "--json":
    print(json.dumps(rows))
else:
    print(f"placed[{len(rows)}]{{errand,direction,machine,state,tried,updated}}:")
    for r in rows:
        print("  " + ",".join('"%s"' % r.get(k, "").replace('"', "'")
                              for k in ("errand", "direction", "machine", "state", "tried", "updated")))
PY
}

verb="${1-}"; shift || true
case "$verb" in
  place) cmd_place "$@" ;;
  take) cmd_take "$@"; exit $? ;;
  list) cmd_list "$@" ;;
  get)
    valid_id "${1-}" || exit 2
    [ -f "$PLACED/$1.meta" ] || { printf 'eindri-place: no placement recorded for %s\n' "$1" >&2; exit 1; }
    if [ -n "${2-}" ]; then sed -n "s/^$2=//p" "$PLACED/$1.meta" | head -1; else cat "$PLACED/$1.meta"; fi ;;
  -h|--help) usage ;;
  *) usage; exit 2 ;;
esac
