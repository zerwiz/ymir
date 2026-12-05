#!/usr/bin/env bash
# test_events_seq.sh — the events store's session and seq (plan 395 item 14).
#   a row carries its session; seq counts up within a day; eight writers at once never share a number; a duplicate
#   takes no number; a session of two lines is refused; check names a torn line and a seq that goes backwards, and
#   lets a row written before seq existed pass.
set -u
ROOT="$(dirname "$(dirname "$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")")")"
EV="$ROOT/bin/records/events.py"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export YMIR_EVENTS_DIR="$W/events"; unset YMIR_SESSION
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
eq()  { [ "$2" = "$3" ] && ok "$1" || bad "$1" "got '$2', wanted '$3'"; }
field() { python3 -c 'import json,sys; print(json.loads(sys.stdin.readline())[sys.argv[1]])' "$1"; }
day="$W/events/2026-12-04.jsonl"
TS=2026-12-04T10:00:00+00:00

python3 -I "$EV" append --source test --kind errand.done --subject "built it" --session s1 --ts "$TS" >/dev/null
YMIR_SESSION=s2 python3 -I "$EV" append --source test --kind fleet.road --subject "none" --ts "$TS" >/dev/null
eq "the first row's seq is 1" "$(sed -n 1p "$day" | field seq)" 1
eq "it carries the session given" "$(sed -n 1p "$day" | field session)" s1
eq "the next row's seq is 2" "$(sed -n 2p "$day" | field seq)" 2
eq "the session defaults to \$YMIR_SESSION" "$(sed -n 2p "$day" | field session)" s2

python3 -I "$EV" append --source test --kind fleet.road --subject "none" --ts "$TS" >/dev/null
eq "a duplicate takes no number" "$(wc -l < "$day" | tr -d ' ')" 2

for i in 1 2 3 4 5 6 7 8; do python3 -I "$EV" append --source test --kind race --subject "step $i" --ts "$TS" >/dev/null & done; wait
eq "eight writers at once make ten rows" "$(wc -l < "$day" | tr -d ' ')" 10
eq "and no number is shared" "$(python3 -c 'import json,sys; s=[json.loads(l)["seq"] for l in open(sys.argv[1])]; print(sorted(s)==list(range(1,11)))' "$day")" True
python3 -I "$EV" check >/dev/null; eq "check passes a clean store" "$?" 0

python3 -I "$EV" append --source test --kind x --subject y --session "$(printf 'a\nb')" --ts "$TS" >/dev/null 2>&1
eq "a session of two lines is refused" "$?" 1

printf '{"ts":"2026-12-03T10:00:00+00:00","source":"old","kind":"k","subject":"s","severity":"INFO","key":"k1","body":""}\n' > "$W/events/2026-12-03.jsonl"
python3 -I "$EV" check >/dev/null; eq "a row written before seq existed passes check" "$?" 0

printf 'not json\n' >> "$day"
o="$(python3 -I "$EV" check)"; rc=$?
[ "$rc" = 1 ] && case "$o" in *"not JSON"*) ok "check names a torn line" ;; *) bad "torn" "$o" ;; esac || bad "torn rc" "$rc $o"
printf '{"ts":"%s","source":"a","kind":"b","subject":"c","severity":"INFO","key":"z","body":"","session":"","seq":1}\n' "$TS" >> "$day"
case "$(python3 -I "$EV" check)" in *"seq does not go up"*) ok "check names a seq that goes backwards" ;; *) bad "backwards" ;; esac

[ "$fail" = 0 ] && printf 'test_events_seq: all passed\n' || { printf 'test_events_seq: FAILED\n'; exit 1; }
