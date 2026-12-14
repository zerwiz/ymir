#!/usr/bin/env bash
# test_lock_standin.sh — the seat-lock stand-in (bin/seat/lock-hold.sh) holds the lock only while no session does
# (P-0103): a live harness session takes it over; a bare shell does not, and a stand-in with a live arm child is kept.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null; rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
mkdir -p "$T/seat" "$T/state" "$T/xdg/ymir"
printf 'sleep 300\n:\n' >"$T/seat/lock-hold.sh"
cp "$(command -v bash)" "$T/pi"   # its comm is then "pi", a harness
bash "$T/seat/lock-hold.sh" & STANDIN=$!; "$T/pi" -c "sleep 300; :" & SESSION=$!; sleep 300 & SHELLPID=$!; PIDS=("$STANDIN" "$SESSION" "$SHELLPID")
sleep 0.3
LOCK="$T/xdg/ymir/brokk.lock"
st() { env -u BROKK_MACHINE_STATE_DIR -u BROKK_HOME -u BROKK_ROOT_OVERRIDE -u BROKK_HOME_KIND \
  XDG_STATE_HOME="$T/xdg" BROKK_STATE_OVERRIDE="$T/state" "$@"; }
hold_by() { printf '%s\n' "$1" >"$LOCK"; rm -f "$LOCK.starttime" "$LOCK.child"; }
acquire_as() { st BROKK_SESSION_PID="$1" bash "$ROOT/bin/records/ymir-state.sh" lock acquire >/dev/null 2>&1; }

hold_by "$STANDIN"
acquire_as "$SHELLPID" && no "a bare shell took the lock from the stand-in" || ok "a process that is no harness does not take it"
acquire_as "$SESSION" && [ "$(cat "$LOCK")" = "$SESSION" ] && ok "a live session takes the lock from the stand-in" || no "the session was refused: owner $(cat "$LOCK")"
acquire_as "$STANDIN" && no "the stand-in took the lock back from a live session" || ok "the stand-in never takes it from a session"

hold_by "$STANDIN"; echo "$SHELLPID" >"$LOCK.child"
acquire_as "$SESSION" && no "a stand-in with a live arm child was taken over" || ok "a stand-in with a live arm child is kept"

# the drain's ack is not refused to the session that may take the lock
hold_by "$STANDIN"
printf 'state=%s \n' "$T/state" >"$T/state/.arm.lease"
printf 'w1\n' >"$T/state/.wake-queue"; cp "$T/state/.wake-queue" "$T/state/.wake-drained"
out="$(st BROKK_SESSION_PID="$SESSION" YMIR_STATE_DIR="$T/state" YMIR_HOME="$T" bash "$ROOT/bin/time/saga-wake-drain.sh" ack 2>&1)"; rc=$?
[ "$rc" != 3 ] && ok "a session may acknowledge past the stand-in" || no "ack refused: $out"

# waiting is cheap (P-0029): while a live session holds the lock the stand-in starts no engine, pass after pass
printf '#!/usr/bin/env bash\necho call >>"%s/calls"\nexec python3 "$@"\n' "$T" >"$T/py"; chmod +x "$T/py"
hold_by "$SESSION"; : >"$T/calls"
# `exec` so the pid kept is the stand-in's own and the trap really ends it
( exec env -u BROKK_MACHINE_STATE_DIR -u BROKK_HOME -u BROKK_ROOT_OVERRIDE -u BROKK_HOME_KIND XDG_STATE_HOME="$T/xdg" \
  BROKK_STATE_OVERRIDE="$T/state" YMIR_ENGINE_PYTHON="$T/py" YMIR_LOCK_HOLD_SECS=0.5 \
  bash "$ROOT/bin/seat/lock-hold.sh" >"$T/hold.log" 2>&1 ) & PIDS+=("$!")
sleep 3; a=$(wc -l <"$T/calls"); sleep 3; b=$(wc -l <"$T/calls")
[ "$b" -eq "$a" ] && [ "$(cat "$LOCK")" = "$SESSION" ] && ok "waiting on a live owner starts no engine ($a calls, then none)" || no "polled hot: $a then $b calls"
kill "$SESSION"; wait "$SESSION" 2>/dev/null; sleep 4
grep -q "acquired" "$T/hold.log" && ok "when the session ends the stand-in takes the lock" || no "not taken: $(cat "$T/hold.log")"

[ "$fail" = 0 ] && echo "test_lock_standin: PASS" || echo "test_lock_standin: FAIL"
exit "$fail"
