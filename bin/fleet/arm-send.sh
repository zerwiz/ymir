#!/usr/bin/env bash
# arm-send.sh — the wire between the fleet's arm holders (plan 253 phase 3 "the wire"; plan 234; RULES/49).
#
#   bin/fleet/arm-send.sh <machine> "<one line>"     hand the arm holder on that machine a signed line
#   bin/fleet/arm-send.sh --to rodd <machine> "<line>"   a line for Rödd's seat (that machine's room; it wakes her)
#   bin/fleet/arm-send.sh --who                      who holds the arm on every machine
#
# WHY. Every machine has an arm holder (the session that holds its Gná lock) and the same door to reach it,
# bin/voice/rodd-arm.sh `tell`, which drops a `signal` wake into the queue that holder reads. But that door only
# reached the holder on its own machine: "a remote route must be nudged on its own host" (plan 253, measured
# 2026-11-11), so one machine's helm could not ask another's anything without a human paste. This carries `tell` over
# the fleet's own roads (hodd/data/fleet.json: user and tailnet name), signed with the sending seat's name, and puts
# the way back in the line, so the receiver can answer with one command.
#
# The law it keeps (RULES/49, plan 234): a message is not delivered until the receiver speaks. A `tell` that lands
# says "handed", never "done"; the answer is what proves it.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR   # the one resolver: env, then recorded, then the default
REG="$HOME_DIR/hodd/data/fleet.json"
me="$(hostname -s)"
seat="$(sed -n 's/^primary=//p' "$HOME/.pi/agent/extensions/.ymir-seat" 2>/dev/null | head -1)"
seat="${YMIR_SEAT_NAME:-${seat:-$me}}"

road() {  # <machine> → user@tailnet, or nothing
  python3 - "$REG" "$1" <<'PY'
import json, sys
h = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
if h.get("user") and h.get("tailnet"): print(f"{h['user']}@{h['tailnet']}")
PY
}
door() {  # <machine> <rodd-arm verb> [args…] — here, or on that machine over its road
  local host="$1"; shift
  if [ "$host" = "$me" ]; then bash "$ROOT/bin/voice/rodd-arm.sh" "$@"; return; fi
  local r; r="$(road "$host")"
  [ -n "$r" ] || { printf 'arm-send: no road to %s in %s\n' "$host" "$REG" >&2; return 2; }
  local q=""; for a in "$@"; do q="$q $(printf '%q' "$a")"; done
  ssh -o BatchMode=yes -o ConnectTimeout=6 "$r" \
    "bash -lc 'd=\${YMIR_RUNTIME_DIR:-\$HOME/ymir-runtime}; [ -f \$d/bin/voice/rodd-arm.sh ] || d=\$HOME/ymir; cd \$d && bash bin/voice/rodd-arm.sh$(printf '%s' "$q" | sed "s/'/'\\\\''/g")'"
}

case "${1:-}" in
  --who)
    for h in $(python3 -c "import json;print(' '.join(k for k,v in (json.load(open('$REG')).get('hosts') or {}).items() if v.get('user') and v.get('tailnet')))"); do
      out="$(timeout 15 bash -c "$(declare -f road door); REG='$REG' me='$me' ROOT='$ROOT'; door '$h' who" 2>&1)"; rc=$?
      case "$rc" in 0) printf '%s\theld\t%s\n' "$h" "$(printf '%s' "$out" | sed -n '2p' | cut -d, -f1-2)" ;;
                     3) printf '%s\tnobody holds the arm\n' "$h" ;;
                     *) printf '%s\tno answer\t%s\n' "$h" "$(printf '%s' "$out" | tail -1 | cut -c1-80)" ;; esac
    done ;;
  ""|-h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
  --to)   # --to rodd <machine> <line>: for Rödd's seat on that machine's room, not for its arm holder
    [ "${2:-}" = rodd ] && [ -n "${3:-}" ] && [ -n "${4:-}" ] || { echo 'arm-send: --to rodd <machine> "<line>"' >&2; exit 2; }
    host="$3"; shift 3
    out="$(door "$host" tell --to rodd --from "$seat ($me)" "$*")"; rc=$?
    printf '%s\n' "$out"
    case "$rc:$out" in
      0:*'"yes","rodd"'*) ;;
      0:*) printf 'arm-send\tFAILED\t%s is older than --to rodd: the line went to its arm holder instead\n' "$host"; exit 1 ;;
    esac
    exit "$rc" ;;
  *)
    host="$1"; shift; text="$*"
    [ -n "$text" ] || { echo "arm-send: give the line to send" >&2; exit 2; }
    # the way back, written so it works on a machine that does not carry this script yet
    back="answer with one command: ssh $(road "$me" || true) 'cd ~/ymir-runtime && bash bin/voice/rodd-arm.sh tell --from YOUR-SEAT \"<your answer>\"' (or bin/fleet/arm-send.sh $me \"<your answer>\")"
    from="$seat ($me)"   # with the sender's proved pane, so bin/agents/reply.sh can answer it
    . "$ROOT/bin/agents/msg-origin.sh" 2>/dev/null && pane="$(_pane_of_self)"
    [ -n "${pane:-}" ] && from="agent $from · herdr pane $pane · $me"
    # what the line claims is checked here, before it is passed on (plan 387); the note never stops a line
    checked="$(timeout 150 python3 -I "$ROOT/bin/agents/claim_check.py" note "$text" </dev/null)" \
      || checked="[claims unchecked: the check did not run]"
    [ -z "$checked" ] || printf 'arm-send\tclaims\t%s\n' "$checked"
    door "$host" tell --from "$from" "$text${checked:+ $checked} — $back"
    rc=$?
    case "$rc" in
      0) printf 'arm-send\thanded\t%s\tto the arm holder on %s; it is delivered when they answer (RULES/49)\n' "$seat" "$host" ;;
      3) printf 'arm-send\tREFUSED\tnobody holds the arm on %s — nothing was handed\n' "$host" ;;
      *) printf 'arm-send\tFAILED\t%s did not take it (exit %s)\n' "$host" "$rc" ;;
    esac
    exit "$rc" ;;
esac
