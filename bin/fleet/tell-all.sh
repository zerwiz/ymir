#!/usr/bin/env bash
# tell-all.sh — one line to every agent in the fleet, or to every agent on one machine (plan 419 part 7).
#
#   bin/fleet/tell-all.sh [--machine <host>] [--from "<who>"] [--dry-run] [--json] stop|pause|resume|report
#   bin/fleet/tell-all.sh [--machine <host>] [--from "<who>"] say "<the words>"
#
# Each herdr pane is told by bin/agents/eindri-send.sh (stamped with --from, noted for reply.sh), each Cloudroom
# thread by `room-cli thread tell` (the threads are read from each machine's room measurement), and a machine whose
# panes cannot be listed is handed to its arm holder by bin/fleet/arm-send.sh. Every target is reported: sent,
# handed, failed or not sent with the reason. Nothing is refused silently.
#
# --from names the sender as eindri-send stamps it; only a caller that KNOWS the Allfather pressed the button may
# write "the Allfather, …" (Bilskirnir's Fleet board does). --dry-run lists the targets and sends nothing.
#
# Exit: 0 every target took it · 1 one or more did not (each named) · 2 usage.

# card:
#   id: fleet-tell-all
#   name: Herör
#   does: send stop, pause, resume, report or any line to every agent in the fleet, or every agent on one machine
#   when: tell all agents; stop every agent; pause the machine's agents; ask every agent to report; broadcast to the fleet
#   run: bin/fleet/tell-all.sh --machine <host> pause
#   effect: write, network
#   test: bin/fleet/tests/test_room_governor.sh
#   reason: fleet-tell.sh and eindri-send.sh reach one agent; this lists every agent on every machine (herdr panes and Cloudroom threads) and tells each through those same roads
# end card
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR
case "${1:-}" in -h|--help|"") sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; [ -n "${1:-}" ] && exit 0; exit 2 ;; esac
exec python3 -I "$ROOT/bin/fleet/tell_all.py" "$HOME_DIR" "$ROOT" "$@"
