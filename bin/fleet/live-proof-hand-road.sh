#!/usr/bin/env bash
# live-proof-hand-road.sh — the live proof plan 393 P4 asks for, run by a person on the seat being proved.
#
# It FAKES NOTHING. Each step prints PASS only for what it measured on this machine just now, UNPROVEN for a step
# that needs a person (a sign-in, an approval, a real send), and FAIL with the line that says what is missing. It
# never sends a letter and never approves one: the last steps print the commands a person runs and the line to
# record. Run it on the hand, on the heart and on one dev seat; the proof is the three outputs side by side.
#
#   live-proof-hand-road.sh                 prove the road, the lender, and the borrow probe on this seat
#
# card:
#   id: live-proof-hand-road
#   does: prove the hand's road and the borrowed mailbox grant on this seat, live, faking nothing
#   when: prove the hand road; live proof of borrowing a mailbox grant; plan 393 P4
#   run: bin/fleet/live-proof-hand-road.sh
#   effect: read, network
#   test: bin/fleet/tests/test_roads_job.sh
#   reason: fleet-status measures roads and mail-borrow lends a grant; neither proves the chain on one seat, and neither says what only a person can prove
# end card
#
# Steps
#   1 road        fleet-status.sh answers for every declared seat, each with the road that answered (not "none")
#   2 record      the measurement was written and is fresh (the digest reads it)
#   3 grant       this seat's own grant (`local`) or the road to a lender (`door`); never both unnamed
#   4 lender      the lender answers the probe over the road, and says it is a lender
#   5 letter      UNPROVEN until a person drafts, approves once and sends; the commands are printed
#
# Exit: 0 every step PASS (step 5 is always UNPROVEN: the live send is a person's act) · 1 a step FAILED · 2 usage.
set -u
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
ROOT="$(dirname "$(dirname "$HERE")")"
case "${1-}" in
  "") ;;
  -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) printf 'error: unknown argument: %s\nhelp: live-proof-hand-road.sh\n' "$1" >&2; exit 2 ;;
esac
STATE=""; [ -r "$ROOT/bin/vault/hoard-lib.sh" ] && . "$ROOT/bin/vault/hoard-lib.sh" && hoard_state_dir STATE 2>/dev/null
[ -n "$STATE" ] || STATE="$ROOT/state"
RECORD="${YMIR_FLEET_ROADS_FILE:-$STATE/fleet-roads.json}"
FAILED=0
pass() { printf 'PASS     %s\n' "$*"; }
fail() { FAILED=1; printf 'FAIL     %s\n' "$*"; }
open() { printf 'UNPROVEN %s\n' "$*"; }
printf 'live proof of the hand road · seat %s · %s\n' "$(hostname -s 2>/dev/null || uname -n)" "$(date -u +%Y-%m-%dT%H:%MZ)"

# 1 — the road, measured now
out="$(timeout 180 bash "$ROOT/bin/fleet/fleet-status.sh" 2>&1)"; rc=$?
if [ "$rc" != 0 ]; then fail "1 road: fleet-status.sh exited $rc: $(printf '%s' "$out" | tail -1 | cut -c1-160)"
elif printf '%s' "$out" | grep -q '^alarm: RED'; then fail "1 road: $(printf '%s' "$out" | grep '^alarm: RED' | head -1 | cut -c1-200)"
else pass "1 road: every declared seat answered, each by a named road"; fi

# 2 — the record is fresh
now="$(date +%s)"; at="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["measured_at"])' "$RECORD" 2>/dev/null || echo 0)"
if [ "$at" -gt 0 ] 2>/dev/null && [ $((now - at)) -le 300 ]; then pass "2 record: written $((now - at))s ago"
else fail "2 record: no fresh measurement at the state shelf"; fi

# 3 — a grant of its own, or a road to one
if bash "$ROOT/systems/snotra/services/letters/mail-send.sh" status >/dev/null 2>&1; then
  pass "3 grant: local — this seat holds its own mailbox grant"; GRANT=local
else
  GRANT=door
  if [ -x "$ROOT/systems/snotra/services/letters/mail-borrow.sh" ]; then pass "3 grant: door — no local grant; the borrow door is present"
  else fail "3 grant: neither a local grant nor a borrow door"; fi
fi

# 4 — the lender answers over the road (only where this seat must borrow)
if [ "${GRANT:-}" = door ]; then
  probe="$(timeout 60 bash "$ROOT/systems/snotra/services/letters/mail-borrow.sh" status 2>&1)"; prc=$?
  if [ "$prc" = 0 ]; then pass "4 lender: $(printf '%s' "$probe" | head -1 | cut -c1-160)"
  else fail "4 lender: $(printf '%s' "$probe" | head -1 | cut -c1-200)"; fi
else
  open "4 lender: not asked — this seat sends with its own grant; prove the lender half from a seat with none"
fi

# 5 — the letter belongs to a person
open "5 letter: a person runs it, once, and records what it printed:"
printf '         bash systems/snotra/services/letters/mail-send.sh draft <the letter source>   # prints a draft id and, when borrowed, "grant · door · borrowed from <seat>"\n'
printf '         bash systems/snotra/services/approve/snotra-approve.sh approve <id>            # the one word, bound to the bytes\n'
printf '         bash systems/snotra/services/letters/mail-send.sh send <id>                    # then read the Runes: sent, not attempted\n'
printf 'The proof stands only when this output exists for the hand, the heart and one dev seat, and step 5 ended in a sent letter.\n'
exit "$FAILED"
