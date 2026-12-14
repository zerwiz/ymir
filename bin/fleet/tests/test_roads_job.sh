#!/usr/bin/env bash
# test_roads_job.sh — the timed fleet measurement and the live-proof script (plan 393 P1, P4).
#
#   1. the job measures, stays silent on a healthy fleet, and tells the arm ONCE for a declared seat with no road
#   2. the same fault is not told again; a changed fault is; a cleared fault resets the memory
#   3. the live proof prints PASS only for what it measured, FAIL for a dark seat, and always leaves the letter
#      UNPROVEN: the real send is a person's act, never faked
# A registry of invented seats and a stand-in ssh; nothing touches a network.
set -u
ROOT="$(dirname "$(dirname "$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")")")"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "$2" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" "$2" ;; *) ok "$1" ;; esac; }

mkdir -p "$WORK/bin" "$WORK/home/hodd/data" "$WORK/home/state"
write_registry() {
  printf '{ "heart": "seat-here", "hosts": { "seat-here": {"roles":["heart"],"user":"ada","tailnet":"seat-here.example"}%s } }' "$1" \
    > "$WORK/home/hodd/data/fleet.json"
}
cat > "$WORK/bin/fake-ssh" <<'S'
#!/usr/bin/env bash
case "$*" in *seat-lit.example*) printf 'abc1234 now\trelease\tnever\t0.1/4\t0\tdown\n' ;; *) exit 255 ;; esac
S
cat > "$WORK/bin/tell" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TELL_LOG"
S
chmod +x "$WORK/bin/"*
export YMIR_HOME="$WORK/home" YMIR_FLEET_REGISTRY="$WORK/home/hodd/data/fleet.json" YMIR_HOST=seat-here \
  YMIR_ROAD_SSH="$WORK/bin/fake-ssh" YMIR_FLEET_ROADS_FILE="$WORK/roads.json" YMIR_ROADS_JOB_STATE="$WORK/shelf" \
  YMIR_ROADS_JOB_TELL="$WORK/bin/tell" TELL_LOG="$WORK/tell.log"
JOB="$ROOT/bin/time/nornir-job-fleet-roads.sh"; PROOF="$ROOT/bin/fleet/live-proof-hand-road.sh"

write_registry ''
: > "$TELL_LOG"; out="$(bash "$JOB" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a fleet with no declared dark seat: exit 0" || bad "healthy exit" "rc=$rc $out"
[ ! -s "$TELL_LOG" ] && ok "a healthy fleet is silent: the arm is not told" || bad "silent" "$(cat "$TELL_LOG")"

write_registry ',"seat-dark":{"roles":["dev"],"user":"ada","tailnet":"seat-dark.example"}'
: > "$TELL_LOG"; out="$(bash "$JOB" 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "a declared seat with no road: exit 3" || bad "dark exit" "rc=$rc $out"
has "the line names the seat" "$out" "seat-dark"
[ "$(wc -l < "$TELL_LOG")" = 1 ] && has "the arm is told once, as a report" "$(cat "$TELL_LOG")" "--class report" || bad "told once" "$(cat "$TELL_LOG")"
bash "$JOB" >/dev/null 2>&1
[ "$(wc -l < "$TELL_LOG")" = 1 ] && ok "the same fault is not told again" || bad "told again" "$(cat "$TELL_LOG")"

write_registry ',"seat-dark":{"roles":["dev"],"user":"ada","tailnet":"seat-dark.example"},"seat-dim":{"roles":["dev"],"user":"ada","tailnet":"seat-dim.example"}'
bash "$JOB" >/dev/null 2>&1
[ "$(wc -l < "$TELL_LOG")" = 2 ] && ok "a changed fault is told" || bad "changed fault" "$(cat "$TELL_LOG")"

write_registry ''
bash "$JOB" >/dev/null 2>&1
[ ! -e "$WORK/shelf/fleet-roads.told" ] && ok "a cleared fault resets the memory" || bad "reset"

# intermittent seats sleep: asleep, never red (and an always-on seat beside them still is)
NAP=',"seat-nap":{"roles":["dev"],"user":"ada","tailnet":"seat-nap.example","intermittent":true},"seat-pocket":{"roles":["hand"],"tailnet":"seat-pocket.example","intermittent":true}'
write_registry "$NAP"
printf '{"measured_at":1,"from":"seat-here","fleet":[{"host":"seat-nap","road":"tailnet","last_seen":%s}]}' "$(($(date +%s)-7200))" > "$WORK/roads.json"
: > "$TELL_LOG"; out="$(bash "$JOB" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "only sleeping seats are dark: exit 0, so cron raises nothing" || bad "asleep exit" "rc=$rc $out"
[ ! -s "$TELL_LOG" ] && ok "the arm is not told about a sleeping seat" || bad "asleep told" "$(cat "$TELL_LOG")"
out="$(bash "$ROOT/bin/fleet/fleet-status.sh")"
has "the table says asleep and when last seen" "$out" "asleep — last seen 2h ago"
has "a seat never seen says so, ssh user or not" "$out" "asleep — never seen by this record"
hasnt "no red line for sleepers" "$out" "RED"
bash "$ROOT/bin/fleet/fleet-status.sh" >/dev/null 2>&1
has "last seen survives the next measurement" "$(bash "$ROOT/bin/fleet/fleet-status.sh" --last)" "last seen 2h ago"
write_registry "$NAP"',"seat-dark":{"roles":["dev"],"user":"ada","tailnet":"seat-dark.example"}'
: > "$TELL_LOG"; out="$(bash "$JOB" 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "an always-on seat that loses its road is still red" || bad "always-on exit" "rc=$rc $out"
has "the arm hears the always-on seat" "$(cat "$TELL_LOG")" "seat-dark"
hasnt "and not the sleepers" "$(cat "$TELL_LOG")" "seat-nap"
rm -f "$WORK/shelf/fleet-roads.told"

# the live proof
write_registry ',"seat-dark":{"roles":["dev"],"user":"ada","tailnet":"seat-dark.example"}'
out="$(bash "$PROOF" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "the proof FAILS while a declared seat is dark" || bad "proof rc" "rc=$rc"
has "step 1 names the dark seat" "$out" "FAIL     1 road"
has "the letter is never claimed" "$out" "UNPROVEN 5 letter"
hasnt "no step claims a send" "$out" "PASS     5"
write_registry ''
out="$(bash "$PROOF" 2>&1)"; rc=$?
has "a lit fleet passes step 1" "$out" "PASS     1 road"
has "the commands a person runs are printed" "$out" "snotra-approve.sh approve"
bash "$PROOF" --nonsense >/dev/null 2>&1; [ "$?" = 2 ] && ok "an unknown argument is a usage error" || bad "usage"

[ "$fail" = 0 ] && printf 'test_roads_job: all passed\n' || { printf 'test_roads_job: FAILED\n'; exit 1; }
