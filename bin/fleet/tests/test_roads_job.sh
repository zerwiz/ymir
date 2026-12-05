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
