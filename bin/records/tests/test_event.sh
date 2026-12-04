#!/usr/bin/env bash
# test_event.sh — the house's one event record (plan 395 item 14).
#   a line has the fixed fields; seq counts up; two writers at once never share a number; a bad type is refused;
#   check names a torn line and a seq that goes backwards; a detail is one short line.
set -u
ROOT="$(dirname "$(dirname "$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")")")"
EV="$ROOT/bin/records/event.py"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export YMIR_EVENT_LOG="$W/events.jsonl" YMIR_SEAT_NAME=test-seat
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
eq()  { [ "$2" = "$3" ] && ok "$1" || bad "$1" "got '$2', wanted '$3'"; }

eq "the first seq is 1" "$(python3 -I "$EV" emit --type errand.done --session s1 --detail "built it")" 1
eq "the next is 2" "$(python3 -I "$EV" emit --type fleet.road.none)" 2
row="$(head -1 "$YMIR_EVENT_LOG")"
for k in '"v": 1' '"seat": "test-seat"' '"session": "s1"' '"seq": 1' '"type": "errand.done"' '"detail": "built it"'; do
  case "$row" in *"$k"*) ok "the line carries $k" ;; *) bad "field $k" "$row" ;; esac
done
case "$row" in *'"time": "20'*Z*) ok "the time is UTC ISO" ;; *) bad "time" "$row" ;; esac

for i in 1 2 3 4 5 6 7 8; do python3 -I "$EV" emit --type race.step >/dev/null & done; wait
eq "eight writers at once make ten lines" "$(wc -l < "$YMIR_EVENT_LOG" | tr -d ' ')" 10
eq "and no number is shared" "$(python3 -c 'import json,sys; s=[json.loads(l)["seq"] for l in open(sys.argv[1])]; print(len(s)==len(set(s)))' "$YMIR_EVENT_LOG")" True
python3 -I "$EV" check >/dev/null; eq "check passes a clean log" "$?" 0

python3 -I "$EV" emit --type "Bad Type" >/dev/null 2>&1; eq "a bad type is refused" "$?" 1
python3 -I "$EV" emit --type x.long --detail "$(printf 'a%.0s' $(seq 1 500))
second line" >/dev/null
eq "a detail is one line of at most 300" "$(tail -1 "$YMIR_EVENT_LOG" | python3 -c 'import json,sys; d=json.loads(sys.stdin.read())["detail"]; print(len(d)<=300 and "\n" not in d)')" True

printf 'not json\n' >> "$YMIR_EVENT_LOG"
o="$(python3 -I "$EV" check)"; rc=$?
[ "$rc" = 1 ] && case "$o" in *"not JSON"*) ok "check names a torn line" ;; *) bad "torn" "$o" ;; esac || bad "torn rc" "$rc $o"
printf '{"v":1,"seq":1,"type":"a.b"}\n' >> "$YMIR_EVENT_LOG"
case "$(python3 -I "$EV" check)" in *"seq does not go up"*) ok "check names a seq that goes backwards" ;; *) bad "backwards" ;; esac
eq "tail gives the last n" "$(python3 -I "$EV" tail 1 | wc -l | tr -d ' ')" 1

[ "$fail" = 0 ] && printf 'test_event: all passed\n' || { printf 'test_event: FAILED\n'; exit 1; }
