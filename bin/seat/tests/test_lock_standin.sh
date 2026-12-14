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

# ── the door: `rodd-arm.sh hold` takes the helm from the stand-in (P-0103) ───────────────────────
# The lock module's rule is one thing; the DOOR that hands a session the helm is another, and until
# 2026-12-14 it refused whenever ANY live pid owned the lock — the stand-in read as another primary,
# so a real session could not take the helm at all. Both cases below run the real verb, from a
# process whose comm is `pi`, as a harness runs it (BROKK_SESSION_PID names that session). YMIR_ROLE
# stands in for the fleet registry, so the holder gate resolves on a machine that carries no home.
mkdir -p "$T/home"
hold_verb() {  # <root> — that tree's rodd-arm.sh hold, run as the pi-named session
  env -u BROKK_MACHINE_STATE_DIR -u BROKK_HOME -u BROKK_ROOT_OVERRIDE -u BROKK_HOME_KIND \
    XDG_STATE_HOME="$T/xdg" BROKK_STATE_OVERRIDE="$T/state" YMIR_STATE_DIR="$T/state" \
    YMIR_HOME="$T/home" YMIR_ROLE=dev YMIR_TELEGRAM_STATE="$T/tg.json" BROKK_SESSION_PID="$SESSION" \
    "$T/pi" -c "bash $(printf '%q' "$1")/bin/voice/rodd-arm.sh hold" 2>&1
}

hold_by "$STANDIN"
out="$(hold_verb "$ROOT")"; rc=$?
[ "$rc" -eq 0 ] && [ "$(cat "$LOCK")" = "$SESSION" ] \
  && ok "hold gives the helm to the pi-named session the stand-in held" \
  || no "hold refused the session: rc=$rc, owner $(cat "$LOCK") — $out"

hold_by "$STANDIN"; echo "$SHELLPID" >"$LOCK.child"
out="$(hold_verb "$ROOT")"; rc=$?
[ "$rc" -ne 0 ] && [ "$(cat "$LOCK")" = "$STANDIN" ] \
  && ok "hold still refuses a stand-in that has a live arm child" \
  || no "hold took a stand-in with a live arm child: rc=$rc, owner $(cat "$LOCK") — $out"
rm -f "$LOCK.child"

# The other half of the guard: a `<lock>.child` that is only a dead pid is no arm behind the stand-in, so the
# session still takes the helm (a stand-in that restarted once leaves exactly that record).
sleep 0.1 & GONE=$!; wait "$GONE" 2>/dev/null
hold_by "$STANDIN"; echo "$GONE" >"$LOCK.child"
out="$(hold_verb "$ROOT")"; rc=$?
[ "$rc" -eq 0 ] && [ "$(cat "$LOCK")" = "$SESSION" ] \
  && ok "hold takes the helm past a dead arm-child record" \
  || no "hold refused past a dead child pid $GONE: rc=$rc, owner $(cat "$LOCK") — $out"
rm -f "$LOCK.child"
# THE CONTROL: the same takeover, run from origin/main's own rodd-arm.sh, is REFUSED — the fault this
# change removes is shown, not claimed. The control retires itself once origin/main carries the guard
# (or when this clone has no base branch to read), so it can never become a red on a merged tree.
MAIN="$T/main"; CONTROL="$T/rodd-arm.main.sh"
if ! git -C "$ROOT" show origin/main:bin/voice/rodd-arm.sh >"$CONTROL" 2>/dev/null; then
  printf 'skip control: no origin/main to read here (a shallow clone without the base branch)\n'
elif grep -q 'lock standin' "$CONTROL"; then
  printf 'skip control: origin/main already carries the stand-in guard\n'
else
  mkdir -p "$MAIN/bin/voice"
  for d in engine records vault seat time notify; do ln -sfn "$ROOT/bin/$d" "$MAIN/bin/$d"; done
  ln -sfn "$ROOT/src" "$MAIN/src"; ln -sfn "$ROOT/.pi" "$MAIN/.pi"; ln -sfn "$ROOT/RULES" "$MAIN/RULES"
  mv "$CONTROL" "$MAIN/bin/voice/rodd-arm.sh"; chmod +x "$MAIN/bin/voice/rodd-arm.sh"
  hold_by "$STANDIN"
  out="$(hold_verb "$MAIN")"; rc=$?
  [ "$rc" -ne 0 ] && [ "$(cat "$LOCK")" = "$STANDIN" ] \
    && ok "control: on origin/main the same takeover is refused — $out" \
    || no "control: origin/main gave the helm to the session (rc=$rc) — the fault was never there"
fi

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
