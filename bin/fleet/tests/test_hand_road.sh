#!/usr/bin/env bash
# blocking-door: daemon — the loop is the fake tailscaled this test writes, which must stay up until killed
# test_hand_road.sh — the hand's road (plan 393 P0 and P1).
#
# A phone could not reach the fleet and nothing said so loudly. Proved here with a registry of invented seats, a
# stand-in tailscale and a stand-in ssh; nothing touches a network:
#   1. road-up raises the userspace daemon, hands the sign-in over once, then reaches the seats through
#      `tailscale nc`, and names every seat it cannot reach
#   2. fleet-status names the road that answered (tailnet-userspace · none + why) and records the measurement
#   3. a declared seat with no road is RED in the table, in --last and in the digest line; a placeholder is not
#   4. road-up refuses a role other than hand; down stops only what it started
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
WORK="$(mktemp -d)"
cleanup() { [ -r "$WORK/ts/tailscaled.pid" ] && kill "$(cat "$WORK/ts/tailscaled.pid")" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "$2" ;; esac; }

mkdir -p "$WORK/bin" "$WORK/home/hodd/data" "$WORK/home/state"
cat > "$WORK/home/hodd/data/fleet.json" <<'J'
{ "heart": "seat-heart", "hosts": {
  "seat-heart": { "roles": ["heart"], "user": "ada", "tailnet": "seat-heart.example" },
  "seat-dark":  { "roles": ["dev"],   "user": "ada", "tailnet": "seat-dark.example" },
  "seat-nouser":{ "roles": ["dev"],   "tailnet": "seat-nouser.example" },
  "seat-phone": { "roles": ["hand"],  "tailnet": "seat-phone.example" },
  "placeholder":{ "roles": ["dev"] } } }
J
# a stand-in daemon: it writes its socket and stays alive
cat > "$WORK/bin/tailscaled" <<'S'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in --socket=*) : > "${a#--socket=}" ;; esac; done
printf '%s\n' "$*" >> "$FAKE_LOG"
while :; do sleep 1; done
S
cat > "$WORK/bin/tailscale" <<'S'
#!/usr/bin/env bash
case "$*" in
  *status*) if [ -e "$FAKE_SIGNED_IN" ]; then echo '{"BackendState":"Running"}'; else echo '{"BackendState":"NeedsLogin"}'; fi ;;
  *" up "*) echo 'To authenticate, visit: https://login.example/a/abc123' ;;
esac
S
# a stand-in ssh: it records its options and answers for the heart only
cat > "$WORK/bin/fake-ssh" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_SSH_LOG"
case "$*" in *ada@seat-heart.example*) printf 'abc1234 now\trelease\tnever\t0.1/4\t0\tdown\n' ;; *) exit 255 ;; esac
S
chmod +x "$WORK/bin/"*
export PATH="$WORK/bin:$PATH" YMIR_HOME="$WORK/home" YMIR_FLEET_REGISTRY="$WORK/home/hodd/data/fleet.json"
export YMIR_TAILSCALE_DIR="$WORK/ts" YMIR_HOST=seat-phone YMIR_ROAD_SSH="$WORK/bin/fake-ssh"
export YMIR_FLEET_ROADS_FILE="$WORK/roads.json" FAKE_LOG="$WORK/daemon.log" FAKE_SSH_LOG="$WORK/ssh.log" FAKE_SIGNED_IN="$WORK/signed-in"

UP="$ROOT/bin/fleet/road-up.sh"
out="$(bash "$UP" --role hand 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "an unsigned node exits 1" || bad "an unsigned node exits 1" "rc=$rc"
has "the daemon is raised" "$out" "daemon: up (userspace)"
has "userspace networking is asked for" "$(cat "$FAKE_LOG")" "--tun=userspace-networking --statedir=$WORK/ts"
has "the sign-in link is handed over" "$out" "https://login.example/a/abc123"
out="$(bash "$UP" --role hand 2>&1)"
has "the second run says it was already handed over" "$out" "sign-in: OWED — handed over"
case "$out" in *login.example*) bad "the link is handed over once" "$out" ;; *) ok "the link is handed over once" ;; esac
[ "$(grep -c . "$FAKE_LOG")" = 1 ] && ok "a second run starts no second daemon" || bad "a second run starts no second daemon" "$(cat "$FAKE_LOG")"

out="$(YMIR_HOST=localhost bash "$UP" --role hand check 2>&1)"
has "an unregistered name is said" "$out" 'set YMIR_HOST to its registry name'
case "$(bash "$UP" --role hand check 2>&1)" in *"set YMIR_HOST"*) bad "a registered name is not warned about" ;; *) ok "a registered name is not warned about" ;; esac

: > "$FAKE_SIGNED_IN"
out="$(bash "$UP" --role hand check 2>&1)"; rc=$?
has "a reached seat names the userspace road" "$out" "seat seat-heart: up (tailnet-userspace) · measured"
has "an unanswering seat is named" "$out" "seat seat-dark: none — no answer over ssh"
has "a seat with no user is named" "$out" "seat seat-nouser: none — no ssh user in the registry"
[ "$rc" = 1 ] && ok "a missing seat exits 1" || bad "a missing seat exits 1" "rc=$rc"
has "ssh goes through tailscale nc" "$(cat "$FAKE_SSH_LOG")" "--socket='$WORK/ts/tailscaled.sock' nc %h %p"

out="$(bash "$ROOT/bin/fleet/fleet-status.sh" 2>&1)"
has "fleet-status names tailnet-userspace" "$out" '"seat-heart","heart","tailnet-userspace"'
has "fleet-status says none and why" "$out" '"no ssh user in the registry"'
has "fleet-status raises the alarm" "$out" "alarm: RED — 2 declared seat(s) with no road"
case "$(printf '%s' "$out" | grep alarm)" in *placeholder*) bad "a placeholder row is no alarm" "$out" ;; *) ok "a placeholder row is no alarm" ;; esac
[ -s "$YMIR_FLEET_ROADS_FILE" ] && ok "the measurement is recorded" || bad "the measurement is recorded"
has "--last shows the age" "$(bash "$ROOT/bin/fleet/fleet-status.sh" --last 2>&1)" 's ago"'
before="$(cksum "$YMIR_FLEET_ROADS_FILE")"
bash "$ROOT/bin/fleet/fleet-status.sh" seat-heart >/dev/null 2>&1
[ "$before" = "$(cksum "$YMIR_FLEET_ROADS_FILE")" ] && ok "one machine does not overwrite the fleet record" || bad "one machine does not overwrite the fleet record"
line="$(SAGA_STATE_DIR="$WORK/home/state" timeout 60 bash "$ROOT/bin/time/saga-session-start.sh" --head 2>/dev/null | grep 'fleet roads')"
has "the session digest shows the red row" "$line" "fleet roads: RED — seat-dark none"

[ -x "$UP" ] && ok "the door is executable (the login block asks for that)" || bad "the door is executable"
export YMIR_LOGIN_PROFILE="$WORK/profile"; printf 'export KEEP=1\n' > "$YMIR_LOGIN_PROFILE"
bash "$UP" --role hand check --at-login >/dev/null 2>&1; bash "$UP" --role hand check --at-login >/dev/null 2>&1
[ "$(grep -c 'road-up.sh" --role hand up' "$YMIR_LOGIN_PROFILE")" = 1 ] && grep -q '^export KEEP=1$' "$YMIR_LOGIN_PROFILE" \
  && ok "the login block is written once and the rest is kept" || bad "the login block" "$(cat "$YMIR_LOGIN_PROFILE")"

has "the ssh block carries the proxy" "$(bash "$ROOT/bin/fleet/roads.sh" docs 2>&1)" "ProxyCommand '"

bash "$UP" --role dev >/dev/null 2>&1; [ $? = 2 ] && ok "a non-hand role is refused" || bad "a non-hand role is refused"
pid="$(cat "$WORK/ts/tailscaled.pid")"
out="$(bash "$UP" --role hand down 2>&1)"
has "down lowers what it started" "$out" "daemon: lowered (pid $pid)"
kill -0 "$pid" 2>/dev/null && bad "the daemon is gone" || ok "the daemon is gone"

[ "$fail" = 0 ] && echo PASS || echo FAIL
exit "$fail"
