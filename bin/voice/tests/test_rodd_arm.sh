#!/usr/bin/env bash
# test_rodd_arm.sh — Rödd may knock on the arm, and only on a LIVE arm: the whole point of
# the door is that it refuses when nobody is holding (plan 223).
#
# The laws this proves, each with a command:
#
#   1. no lease            → `tell` refuses with exit 3 and writes NOTHING (the false green
#                            this house keeps paying for: a voice that says "sent" to nobody)
#   2. a dead pid          → still no arm; a leftover lease cannot be mistaken for a holder
#   3. a stale heartbeat   → still no arm; freshness is the watcher's own threshold
#   4. a live lease        → the wake lands in the LEASE's queue (never a hardcoded state),
#                            one line per message, text intact, key `rodd-<epoch>`
#   5. a state dir the lease does not name → refused, never created
#   6. hear                → reads the arm's own room, advances a cursor, deletes nothing
#
# The door's own `--self-test` covers the same ground with a synthetic seat; this file is the
# independent judge, run by CI (`bin/gates/ci-verify.sh`), so a door that lies to itself is
# caught by a caller that does not share its assumptions.
#
# Usage: test_rodd_arm.sh
# Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
DOOR="$ROOT/bin/voice/rodd-arm.sh"

pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
want_rc() { if [ "$rc" = "$1" ]; then ok "$2"; else bad "$2" "expected rc=$1, got rc=$rc · out=$(printf '%s' "$out" | head -2 | tr '\n' ' ') · err=$(printf '%s' "$err" | head -1)"; fi; }
starttime_of() { sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | awk '{print $20}'; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
STATE="$TMP/state"
LEASE="$STATE/.arm.lease"
mkdir -p "$STATE"
export YMIR_STATE_DIR="$STATE"
export RODD_ARM_LEASE="$LEASE"
export BROKK_WATCH_HEARTBEAT_STALE_SECONDS="${BROKK_WATCH_HEARTBEAT_STALE_SECONDS:-60}"

# a throwaway voice seat: only its proof makes a tell Rödd's (bin/voice/voice_word.py)
export YMIR_VOICE_KEY="$TMP/voice-key" YMIR_VOICE_SIGNERS="$TMP/voice-signers" XDG_STATE_HOME="$TMP/xdg"
python3 "$ROOT/bin/voice/voice_word.py" enroll >/dev/null
proof() { python3 "$ROOT/bin/voice/voice_word.py" sign "$1"; }
run() { out="$(bash "$DOOR" "$@" 2>"$TMP/err")"; rc=$?; err="$(cat "$TMP/err")"; }
write_lease() {  # <pid> <heartbeat> [state]
  printf 'pid=%s starttime=%s gen=3 mode=test session=none heartbeat=%s state=%s\n' \
    "$1" "$(starttime_of "$1")" "$2" "${3:-$STATE}" >"$LEASE"
}

printf 'test_rodd_arm\n'

# ── 1 · no lease ──────────────────────────────────────────────────────────────
run who
want_rc 3 "who with no lease exits 3"
case "$out" in *"no arm is held"*) ok "who with no lease says 'no arm is held'" ;; *) bad "who with no lease says 'no arm is held'" "$out" ;; esac

run tell "the window is too wide"
want_rc 3 "tell REFUSES with no lease"
[ ! -e "$STATE/.wake-queue" ] && ok "a refused tell writes no queue" || bad "a refused tell writes no queue" "$(cat "$STATE/.wake-queue")"

# ── 2 · a lease naming a dead process ─────────────────────────────────────────
write_lease 999999 "$(date +%s)"
run tell "nobody home"
want_rc 3 "a dead pid is not an arm"

# ── 3 · a stale heartbeat ─────────────────────────────────────────────────────
write_lease "$$" "$(( $(date +%s) - 3600 ))"
run who
want_rc 3 "a stale heartbeat is not an arm"

# ── 4 · a live arm: the queue the LEASE names ─────────────────────────────────
write_lease "$$" "$(date +%s)"
run who
want_rc 0 "a live lease exits 0"
case "$out" in *"$STATE"*) ok "who names the lease's state dir" ;; *) bad "who names the lease's state dir" "$out" ;; esac

run tell --proof "$(proof 'hand this on with a tab')" "$(printf 'hand this\ton\nwith a tab')"
want_rc 0 "tell hands the message over"
[ -s "$STATE/.wake-queue" ] && ok "the wake landed in the lease's queue" || bad "the wake landed in the lease's queue" "no queue at $STATE/.wake-queue"
if [ -s "$STATE/.wake-queue" ]; then
  line="$(cat "$STATE/.wake-queue")"
  [ "$(awk 'END{print NR}' "$STATE/.wake-queue")" = 1 ] && ok "one wake is one line" || bad "one wake is one line" "$line"
  # THE ARITY IS THE QUEUE'S, THE TABS ARE THIS TEST'S (2026-11-20). The queue line gained a class
  # field and this assertion, hardcoded to five, turned the whole-tree gate red for every branch
  # while nothing was wrong with the message. What this proves is narrower and still true: a message
  # carrying its own tabs does not produce more fields than a message carrying none.
  tabbed_fields="$(printf '%s' "$line" | awk -F'\t' '{print NF}')"
  [ "$(printf '%s' "$line" | cut -f3)" = signal ] && ok "the wake's kind is signal" || bad "the wake's kind is signal" "$line"
  case "$(printf '%s' "$line" | cut -f4)" in rodd-*) ok "the wake's key is rodd-<epoch>" ;; *) bad "the wake's key is rodd-<epoch>" "$line" ;; esac
  case "$(printf '%s' "$line" | cut -f5)" in *Rödd*) ok "the wake names Rödd" ;; *) bad "the wake names Rödd" "$line" ;; esac
  case "$(printf '%s' "$line" | cut -f5)" in *"hand this on with a tab"*) ok "the text survives, flattened" ;; *) bad "the text survives, flattened" "$line" ;; esac
fi
run tell "a control line with no tabs of its own"
control_fields="$(tail -n1 "$STATE/.wake-queue" | awk -F'\t' '{print NF}')"
[ "${tabbed_fields:-0}" = "${control_fields:-x}" ] && ok "a message's own tabs add no fields" \
  || bad "a message's own tabs add no fields" "tabbed=${tabbed_fields:-?} control=${control_fields:-?}"

before_tell="$(awk 'END{print NR}' "$STATE/.wake-queue")"
run tell "and a second"
after_tell="$(awk 'END{print NR}' "$STATE/.wake-queue")"
[ "$after_tell" -eq $((before_tell + 1)) ] && ok "a second tell does not overwrite the first" \
  || bad "a second tell does not overwrite the first" "before=$before_tell after=$after_tell $(cat "$STATE/.wake-queue")"

# ── 5 · a state dir the lease does not name ───────────────────────────────────
write_lease "$$" "$(date +%s)" "$TMP/not-there"
run tell "nowhere"
want_rc 3 "a state dir the lease does not name is refused"
[ ! -d "$TMP/not-there" ] && ok "the door invented no state dir" || bad "the door invented no state dir" "$TMP/not-there exists"
write_lease "$$" "$(date +%s)"

# ── 6 · hear: the arm's room, a cursor, and nothing deleted ───────────────────
run hear
want_rc 0 "hear with no replies yet exits 0"
[ ! -s "$STATE/rodd/room.jsonl" ] && ok "hear created no room of its own" || bad "hear created no room of its own" "a room appeared"

mkdir -p "$STATE/rodd"
printf '%s\n' '{"ts":"2026-11-08T21:20:00Z","from":"hoenir","text":"narrow it, then re-run"}' >"$STATE/rodd/room.jsonl"
before="$(cksum <"$STATE/rodd/room.jsonl")"
run hear
want_rc 0 "hear reads the arm's reply"
case "$out" in *"narrow it, then re-run"*) ok "the reply's text is readable" ;; *) bad "the reply's text is readable" "$out" ;; esac
[ "$(cksum <"$STATE/rodd/room.jsonl")" = "$before" ] && ok "reading changed nothing in the room" || bad "reading changed nothing in the room" "the room was modified"
[ -s "$STATE/rodd/.cursor" ] && ok "the cursor was advanced" || bad "the cursor was advanced" "no cursor file"
run hear
case "$out" in *"narrow it, then re-run"*) bad "a heard reply is not repeated" "$out" ;; *) ok "a heard reply is not repeated" ;; esac
[ "$(awk 'END{print NR}' "$STATE/rodd/room.jsonl")" = 1 ] && ok "the reply is still in the room" || bad "the reply is still in the room" "the room lost a line"

# ── 7 · the door's own word on itself ─────────────────────────────────────────
if out="$(bash "$DOOR" --self-test 2>&1)"; then ok "the door's --self-test passes"
else bad "the door's --self-test passes" "$(printf '%s' "$out" | grep -E '^  (FAIL|rodd-arm self-test)' | head -5 | tr '\n' ' ')"; fi

# ── 8 · the lease names the holder's role (plan 254 B1) ──────────────────────
printf 'pid=%s starttime=%s gen=3 mode=test role=rodd session=none heartbeat=%s state=%s\n' \
  "$$" "$(starttime_of "$$")" "$(date +%s)" "$STATE" >"$LEASE"
run who
want_rc 0 "who with a role=rodd lease exits 0"
case "$out" in *'"rodd"'*) ok "who reads the role from the lease" ;; *) bad "who reads the role from the lease" "$out" ;; esac
run --check
case "$out" in *'"rodd"'*) ok "--check reads the role too" ;; *) bad "--check reads the role too" "$out" ;; esac
write_lease "$$" "$(date +%s)"
run who
case "$out" in *'"unknown"'*) ok "who reads role=unknown when the lease carries none" ;; *) bad "who reads role=unknown when the lease carries none" "$out" ;; esac

# ── 8b · who is ONE row of the helm's identity (plans 254 B1b/B1c · 257 H8) ───
printf 'pid=%s starttime=%s gen=40 mode=systemd role=counsellor session=none heartbeat=%s state=%s seat=Hoenir charter=planning,mail,the-work-in-hand,dispatch-on host=seat-host machine=seat-host fleetrole=dev fleet=the-ymir-fleet pin=4b09c4a1 pin_behind=162 identity=held missing=none\n' \
  "$$" "$(starttime_of "$$")" "$(date +%s)" "$STATE" >"$LEASE"
run who
want_rc 0 "who with an identity lease exits 0"
rows="$(printf '%s\n' "$out" | grep -c '^  "')"
[ "$rows" = 1 ] && ok "who prints ONE row" || bad "who prints ONE row" "$out"
for want in '"Hoenir"' '"counsellor"' 'planning · mail · the work in hand · dispatch on' '"seat-host"' '"dev"' '"4b09c4a1"' '"162"' '"40"' "\"$$\""; do
  case "$out" in *"$want"*) ok "who carries $want" ;; *) bad "who carries $want" "$out" ;; esac
done
out="$(bash "$ROOT/bin/seat/helm-identity.sh" --lease "$LEASE" --line)"
case "$out" in "helm: Hoenir · counsellor · planning · mail · the work in hand · dispatch on · seat-host · dev · pin 4b09c4a1 (162 behind) · gen 40 · pid $$ · heartbeat "*) ok "the digest line reads as one sentence" ;; *) bad "the digest line reads as one sentence" "$out" ;; esac
# a lease that carries no identity renders unnamed/none — never an invented name (Rule 44)
write_lease "$$" "$(date +%s)"
run who
case "$out" in *'"unnamed"'*) ok "a lease with no seat renders unnamed" ;; *) bad "a lease with no seat renders unnamed" "$out" ;; esac
case "$out" in *planning*) bad "a lease with no charter invents none" "$out" ;; *) ok "a lease with no charter invents none" ;; esac
# a read-only holder says so, and names the field
printf 'pid=%s starttime=%s gen=4 mode=daemon role=rodd session=none heartbeat=%s state=%s seat=unnamed host=seat-host fleetrole=none identity=readonly missing=fleetrole\n' \
  "$$" "$(starttime_of "$$")" "$(date +%s)" "$STATE" >"$LEASE"
out="$(bash "$ROOT/bin/seat/helm-identity.sh" --lease "$LEASE" --line)"
case "$out" in *"READ-ONLY (missing fleetrole)"*) ok "a read-only lease names the missing field" ;; *) bad "a read-only lease names the missing field" "$out" ;; esac
write_lease "$$" "$(date +%s)"

# ── 9 · hold and release (plan 254 B5) ────────────────────────────────────────
export BROKK_MACHINE_STATE_DIR="$TMP/lockdir" BROKK_SESSION_PID="$$"
# hold is refused when the machine cannot resolve its fleet role (B1c): no registry, no role
mkdir -p "$TMP/nohome"
out="$(env -u YMIR_ROLE YMIR_HOME="$TMP/nohome" bash "$DOOR" hold 2>&1)"; rc=$?
want_rc 3 "hold with no resolvable fleet role is refused"
case "$out" in *fleetrole*) ok "the refusal names fleetrole" ;; *) bad "the refusal names fleetrole" "$out" ;; esac
[ ! -s "$BROKK_MACHINE_STATE_DIR/brokk.lock" ] && ok "a refused hold took no lock" || bad "a refused hold took no lock" "lock present"
export YMIR_ROLE=dev
mkdir -p "$BROKK_MACHINE_STATE_DIR"
run_hold() { out="$(bash "$DOOR" hold "$@" 2>"$TMP/err")"; rc=$?; err="$(cat "$TMP/err")"; }
run_release() { out="$(bash "$DOOR" release 2>"$TMP/err")"; rc=$?; err="$(cat "$TMP/err")"; }

run_hold --role rodd
want_rc 0 "hold on a vacant helm exits 0"
[ -s "$BROKK_MACHINE_STATE_DIR/brokk.lock" ] && ok "hold took the lock" || bad "hold took the lock" "no lock at $BROKK_MACHINE_STATE_DIR"
grep -q 'role=rodd session=' "$STATE/.arm.role" 2>/dev/null && ok "hold wrote the role sidecar" \
  || bad "hold wrote the role sidecar" "$(cat "$STATE/.arm.role" 2>/dev/null)"
grep -q 'role=rodd session=[0-9]* seat=[^ ]* charter=[^ ]*' "$STATE/.arm.role" 2>/dev/null && ok "hold names the seat and charter in the sidecar" \
  || bad "hold names the seat and charter in the sidecar" "$(cat "$STATE/.arm.role" 2>/dev/null)"
grep -q 'hold: Rödd takes the helm' "$STATE/rodd/room.jsonl" 2>/dev/null && ok "hold announced the handover in the room" \
  || bad "hold announced the handover in the room" "$(cat "$STATE/rodd/room.jsonl" 2>/dev/null)"

run_release
want_rc 0 "release gives the helm back"
[ ! -s "$BROKK_MACHINE_STATE_DIR/brokk.lock" ] && ok "release dropped the lock" || bad "release dropped the lock" "lock still names $(cat "$BROKK_MACHINE_STATE_DIR/brokk.lock" 2>/dev/null)"
[ ! -e "$STATE/.arm.role" ] && ok "release cleared the role sidecar" || bad "release cleared the role sidecar" "sidecar still present"
grep -q 'release: Rödd gives the helm back' "$STATE/rodd/room.jsonl" 2>/dev/null && ok "release announced the handover" \
  || bad "release announced the handover" "$(cat "$STATE/rodd/room.jsonl" 2>/dev/null)"

# ── 10 · a hold declares the CALLER's role, never Rödd's (2026-11-19) ─────────
# A session whose harness is pi leases the counsellor role; an unknown harness is the
# counsellor too; only an explicit --role rodd writes rodd. No hand edit of the sidecar.
# The fake harness is a SCRIPT named `pi`, not a copied `sleep`: on a runner whose coreutils is
# one multi-call binary, `sleep` renamed `pi` exits at once, the session pid is dead before the
# hold, and the hold refuses rc=3 ("not alive") — red in CI, green on a seat. A script's comm is
# its own file name, and it stays alive by waiting on a child.
mkdir -p "$TMP/fakebin"
# (The interpreter path is absolute: `#!/usr/bin/env bash` re-execs bash and the comm becomes `bash`.)
{
  printf '#!%s\n' "$(command -v bash)"
  printf '%s\n' 'trap '\''kill $c 2>/dev/null; exit 0'\'' TERM INT' 'sleep 600 & c=$!' 'wait $c'
} >"$TMP/fakebin/pi"
chmod +x "$TMP/fakebin/pi"
"$TMP/fakebin/pi" & fake_pi=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ "$(tr -d '\n' <"/proc/$fake_pi/comm" 2>/dev/null)" = pi ] && break; sleep 0.1; done
if kill -0 "$fake_pi" 2>/dev/null && [ "$(tr -d '\n' <"/proc/$fake_pi/comm" 2>/dev/null)" = pi ]; then
  ok "the fake pi seat stands (alive, comm=pi)"
else
  bad "the fake pi seat stands (alive, comm=pi)" "pid $fake_pi comm=$(cat "/proc/$fake_pi/comm" 2>/dev/null || echo gone)"
fi
BROKK_SESSION_PID="$fake_pi" run_hold
want_rc 0 "a hold from a pi seat exits 0"
grep -q "^role=counsellor session=$fake_pi " "$STATE/.arm.role" 2>/dev/null && ok "a pi seat's hold leases the counsellor role" \
  || bad "a pi seat's hold leases the counsellor role" "$(cat "$STATE/.arm.role" 2>/dev/null)"
case "$out" in *'"counsellor"'*) ok "the hold row names the role" ;; *) bad "the hold row names the role" "$out" ;; esac
grep -q 'hold: the counsellor' "$STATE/rodd/room.jsonl" 2>/dev/null && ok "the room names the counsellor, not Rödd" \
  || bad "the room names the counsellor, not Rödd" "$(tail -1 "$STATE/rodd/room.jsonl" 2>/dev/null)"
BROKK_SESSION_PID="$fake_pi" run_release
want_rc 0 "the counsellor releases the helm"
grep -q 'release: the counsellor gives the helm back' "$STATE/rodd/room.jsonl" 2>/dev/null && ok "the release names the counsellor" \
  || bad "the release names the counsellor" "$(tail -1 "$STATE/rodd/room.jsonl" 2>/dev/null)"
out="$(bash "$DOOR" hold --role steward 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && ok "an unknown --role is refused" || bad "an unknown --role is refused" "$out"
# A release whose sidecar is gone names the releasing session's own role, never Rödd.
BROKK_SESSION_PID="$fake_pi" run_hold
rm -f "$STATE/.arm.role"
BROKK_SESSION_PID="$fake_pi" run_release
want_rc 0 "a release with no sidecar exits 0"
tail -1 "$STATE/rodd/room.jsonl" 2>/dev/null | grep -q 'release: the counsellor gives the helm back' && ok "a release with no sidecar names the caller's own role" \
  || bad "a release with no sidecar names the caller's own role" "$(tail -1 "$STATE/rodd/room.jsonl" 2>/dev/null)"
kill "$fake_pi" 2>/dev/null || true

bash -c 'sleep 600' & other=$!
printf '%s\n' "$other" > "$BROKK_MACHINE_STATE_DIR/brokk.lock"
run_hold
want_rc 3 "hold on a live holder refuses with the holder named"
case "$err" in *"held by another live session"*) ok "the refusal names the holder" ;; *) bad "the refusal names the holder" "$err" ;; esac
kill "$other" 2>/dev/null || true
unset BROKK_MACHINE_STATE_DIR BROKK_SESSION_PID YMIR_ROLE

printf 'test_rodd_arm: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
