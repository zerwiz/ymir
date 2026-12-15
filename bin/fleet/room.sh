#!/usr/bin/env bash
# room.sh — how much room each machine has: free cores, load, heat, memory, swap, GPU, agents (shown, never a
# limit) and what the governor paused, measured (plan 419 parts 6-8). The governor's reading and the board's.
#
#   bin/fleet/room.sh [--json]                 this machine, measured now
#   bin/fleet/room.sh --fleet [--json] [--fresh]   every fleet machine over its road (cached 60 s); the silent named
#   bin/fleet/room.sh board [--json] [--fresh]     the fleet board: every machine's room and every claim's progress
#   bin/fleet/room.sh place [--exclude a,b] [--heavy] [--json]   every other machine with room, roomiest first
#       (free cores, discounted by low memory and heat) — where eindri-start places a held errand; exit 3 none
#
# The fleet is every machine in the home's registry (hodd/data/fleet.json) with a builder budget
# (hosts.<host>.builders) and a road, and this machine. The measurement (room_measure.py) is piped over ssh, so a
# machine whose pin is older than this file is measured too. The limits and the verdict: bin/fleet/room.py.
#
# Exit: 0 read · 2 usage.

# card:
#   id: fleet-room
#   name: Rúm
#   does: measure how much room every fleet machine has — free cores, heat, memory, swap, GPU, agents, paused workers
#   when: how much room is on the machine; is the machine overloaded; fleet load; which machine has room; free cores; status board
#   run: bin/fleet/room.sh --fleet
#   effect: read, network
#   test: bin/fleet/tests/test_room_governor.sh
#   reason: builder-budget.sh counts herdr builders on one machine only, and box-watch names culprits after the fact; nothing measured every machine's room in one place or counted Cloudroom threads
# end card
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR
case "${1:-}" in
  -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --fleet) shift; exec python3 -I "$ROOT/bin/fleet/room.py" "$HOME_DIR" fleet "$@" ;;
  board) shift; exec python3 -I "$ROOT/bin/fleet/room.py" "$HOME_DIR" board "$@" ;;
  place) shift; exec python3 -I "$ROOT/bin/fleet/room.py" "$HOME_DIR" place "$@" ;;
  ""|--json) exec python3 -I "$ROOT/bin/fleet/room.py" "$HOME_DIR" here "$@" ;;
  *) echo "room: unknown argument $1 (--fleet | board | place | --json)" >&2; exit 2 ;;
esac
