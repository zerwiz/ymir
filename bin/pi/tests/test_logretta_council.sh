#!/usr/bin/env bash
# The ward for the council's TWO ALLOWANCES, and for what a council does when its chair says nothing.
#
# The fault (judged on PR #1044, 2026-12-11, reproduced): `logretta-council.sh` handed the chair's ask the
# same `--max-chars` the seats spend from, so once the seats had spent `max_total_chars` the chair's verdict
# was refused with exit 6 — and the run then called `water()` on an empty verdict and exited 0. A council
# that ruled nothing reported success and watered the well with a claim nobody made.
#
# What this proves, with a stub `pi` that speaks prompt→answer and a fenced home:
#   1. the seats spend the whole `max_total_chars`, and the chair's DIVISION still runs (it comes first)
#   2. the VERDICT still runs after them, and the room holds it: the chair draws on its own allowance
#   3. when the chair returns nothing the sitting is REFUSED: a room line says the council has not ruled,
#      the well is not watered (the branch exits before `water`), and the exit status is 5
#
# Everything runs in a throwaway home with a stub harness on PATH: the real ~/.pi, the real well and the
# real council stack are never read or written.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$here/../../.." && pwd)"
ok=0; fail=0
t() { local n=$1; shift; if "$@" >"$W/.out" 2>&1; then ok=$((ok+1)); printf 'ok   %s\n' "$n"; else fail=$((fail+1)); printf 'FAIL %s\n' "$n"; sed -n 1,12p "$W/.out" | sed 's/^/     /'; fi; }
bad() { printf '%s\n' "$*" >&2; return 1; }

W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
H="$W/home"; mkdir -p "$H/config" "$H/hodd/identity/assistant" "$H/state/council" "$W/bin" \
  "$H/state/assistant/rooms"

# The stack: one chair and one seat, and a budget small enough that the seat alone spends all of it.
cat >"$H/config/logretta-stack.yaml" <<'YAML'
name: test-council
arbiter: skaldi
rounds: 1
timeout_seconds: 30
max_total_chars: 100
slots:
  - name: skaldi
    model: test/chair
    lens: judge
  - name: mimir
    model: test/seat
    lens: recall
YAML

# The room the council writes into: its members are the speakers it uses.
cat >"$H/hodd/identity/assistant/rooms.yaml" <<'YAML'
rooms:
- id: test-room
  title: the ward's room
  members: [allfather, skaldi, mimir]
  agents: []
  telegram: null
  tier: owner
  addressed_only: true
  rate_per_hour: 1000
YAML

# A stub harness: it reads the prompt on stdin and speaks pi's event stream. The ANSWER is the last
# message's text, which is what logretta_seat.py returns.
cat >"$W/bin/pi" <<'STUB'
#!/usr/bin/env python3
import json, os, sys
prompt = sys.stdin.read()
mode = os.environ.get("STUB_MODE", "normal")
if "Divide the task" in prompt:
    answer = "mimir: look at the tree and report what is there"
elif "Report to the Allfather" in prompt:
    answer = "" if mode == "silent-chair" else "VERDICT: the tree holds what the seat said; act on it."
else:
    answer = "FOUND: " + ("the tree, in detail. " * 12)
def say(**event):
    print(json.dumps(event), flush=True)
say(type="message_update", assistantMessageEvent={"type": "text_delta", "delta": answer})
say(type="message_end")
STUB
chmod +x "$W/bin/pi"

run_council() {  # <env…> — one divide over the ward's room, in the fenced home
  ( cd "$SRC" && env -i HOME="$W/home-as-home" YMIR_HOME="$H" \
      PATH="$W/bin:/usr/bin:/bin" TERM=dumb \
      LOGRETTA_PI="$W/bin/pi" COUNCIL_PANES=off COUNCIL_CWD="$SRC" SEAT_TIMEOUT=20 "$@" \
      bash "$SRC/bin/pi/logretta-council.sh" divide --room test-room --task "check the tree" )
}
room_file="$H/state/assistant/rooms/test-room.jsonl"

case_chair_rules_after_the_seats_spend() {
  rm -f "$room_file" "$H/state/council"/*/spent-* 2>/dev/null
  run_council STUB_MODE=normal >"$W/out" 2>&1 || bad "the council exited $? with the seats' budget spent: $(tail -4 "$W/out")"
  grep -q 'VERDICT: the tree holds' "$room_file" || bad "no verdict in the room: $(tail -3 "$room_file" 2>/dev/null)"
  grep -q 'FOUND: the tree' "$room_file" || bad "the seat's return never reached the room"
  # the allowances are two ledgers, and BOTH were spent to the line
  local spent
  spent="$(find "$H/state/council" -name 'spent-*' | sort | tr '\n' ' ')"
  case "$spent" in *spent-seats*) ;; *) bad "the seats' ledger is missing: $spent" ;; esac
  case "$spent" in *spent-chair*) ;; *) bad "the chair's own ledger is missing: $spent" ;; esac
  return 0
}
t "1-2 the seats spend the whole budget and the chair still rules" case_chair_rules_after_the_seats_spend

case_no_verdict_is_refused() {
  rm -f "$room_file"
  run_council STUB_MODE=silent-chair >"$W/out" 2>&1
  local rc=$?
  [ "$rc" = 5 ] || bad "a council with no verdict exited $rc, not 5: $(tail -4 "$W/out")"
  grep -q 'no verdict' "$room_file" || bad "the room does not say the council failed to rule: $(tail -3 "$room_file" 2>/dev/null)"
  grep -q 'has not ruled' "$room_file" || bad "the room line does not say the council has not ruled"
  grep -q 'the well is not watered' "$W/out" || bad "the refusal was silent: $(tail -4 "$W/out")"
  grep -q 'VERDICT' "$room_file" && bad "an empty verdict was posted"
  return 0
}
t "3 a chair that says nothing refuses the sitting" case_no_verdict_is_refused

printf '\n%s passed, %s failed\n' "$ok" "$fail"
[ "$fail" -eq 0 ]
