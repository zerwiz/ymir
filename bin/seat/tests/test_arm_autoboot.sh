#!/usr/bin/env bash
# test_arm_autoboot.sh — the heart's arm comes back by itself (plan 392 step 1), proved with stand-ins.
#
#   1. who is the heart: no fleet file, a fleet of one, a fleet (heart · dev), an unreadable registry
#   2. install by role on a fresh scratch HOME: the heart gets ymir-arm.service (and the herdr server),
#      every other machine gets ymir-arm-watch.timer; a machine that changes sides has the old one off
#   3. seating: lock holder parked and restored, pi seated once, channel connected, a second run changes
#      nothing, a live foreign channel or lock holder is never robbed, no channel configured is fine
#   4. the watch ends non-zero when the arm is lost, so the unit seats it again
#   5. the outside watcher: skipped on the heart and on a single machine; two bad checks → one message,
#      recovery → one message, an unsent message is tried again
#
# Everything runs in a temp HOME with fake herdr, systemctl, loginctl and ssh. A "pi" is a sleeping
# process. No real unit, pane, lock, bot or machine is touched.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# a clean environment: a seat's own BROKK_*/YMIR_*/XDG_* must never reach the doors under test
if [ -z "${ARM_TEST_CLEAN:-}" ]; then
  exec env -i ARM_TEST_CLEAN=1 PATH="$PATH" LANG="${LANG:-C.UTF-8}" bash "${BASH_SOURCE[0]}" "$@"
fi
T="$(mktemp -d)"
cleanup() { [ -n "${STUB_T:-}" ] && systemctl --user stop ymir-seat-lock.service 2>/dev/null; for f in "$T"/pids/*; do [ -e "$f" ] && kill "$(basename "$f")" 2>/dev/null; done; rm -rf "$T"; }
trap cleanup EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n     %s\n' "$1" "${2:-}"; }
t()   { local name=$1; shift; if "$@"; then ok "$name"; else bad "$name" "${OUT:-}"; fi; }
has() { case "$OUT" in *"$1"*) ok "$2" ;; *) bad "$2" "want '$1' in: $(printf '%s' "$OUT" | tail -4 | tr '\n' ' ')" ;; esac; }
count() { local n; n="$(grep -c -- "$1" "$2" 2>/dev/null)"; printf '%s' "${n:-0}"; }

export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state" XDG_CACHE_HOME="$T/home/.cache"   # allow-home-default: the test fences HOME in a temp dir
export YMIR_HOME="$T/ymirhome" YMIR_STATE_DIR="$T/state" YMIR_HOST=box
export YMIR_UNIT_DIR="$T/units" YMIR_APPLICATIONS_DIR="$T/apps" YMIR_AUTOSTART_DIR="$T/autostart"
export YMIR_RUNTIME_DIR="$T/pin" BROKK_MACHINE_STATE_DIR="$T/machine" YMIR_ARM_NAP=0
REG="$YMIR_HOME/hodd/data/fleet.json"
mkdir -p "$HOME" "$YMIR_HOME/hodd/data" "$YMIR_STATE_DIR" "$T/pin/.git" "$T/pids" "$T/herdr" "$T/stubs" "$BROKK_MACHINE_STATE_DIR"

# ── the stand-ins ────────────────────────────────────────────────────────────
cat >"$T/stubs/herdr" <<'STUB'
#!/usr/bin/env bash
S="$STUB_T/herdr"; echo "herdr $*" >>"$STUB_T/calls"
case "$1 $2" in
  "status server") echo "status: running" ;;
  "workspace list") if [ -e "$S/ws" ]; then echo '{"result":{"workspaces":[{"label":"arm","workspace_id":"wA"}]}}'
                    else echo '{"result":{"workspaces":[]}}'; fi ;;
  "workspace create") : >"$S/ws"; echo '{"result":{"root_pane":{"pane_id":"wA:p1"}}}' ;;
  # a GHOST pane (restored from herdr's snapshot with no terminal behind it) is listed FIRST and answers
  # pane_not_found to every verb, as w3T:p1 did on the heart; tabs opened by `tab create` are listed after it
  "pane list") printf '{"result":{"panes":[{"pane_id":"wA:g0"},{"pane_id":"wA:p1"}'
               for t in $(cat "$S/tabs" 2>/dev/null); do printf ',{"pane_id":"%s"}' "$t"; done; printf ']}}\n' ;;
  "tab create") n=$(( $(wc -l <"$S/tabs" 2>/dev/null || echo 0) + 2 )); echo "wA:p$n" >>"$S/tabs"
                echo "{\"result\":{\"tab\":{\"tab_id\":\"wA:t$n\"},\"root_pane\":{\"pane_id\":\"wA:p$n\"}}}" ;;
  "pane close") sed -i "/^$3\$/d" "$S/tabs" 2>/dev/null ;;
  # the names (plan 460): a pane's label and its agent's name, each kept per pane
  "pane rename") echo "$4" >"$S/label-$3" ;;
  "agent rename") echo "$4" >"$S/name-$3" ;;
  "agent list") printf '{"result":{"agents":['; sep=""
                for f in "$S"/name-*; do [ -e "$f" ] || continue
                  printf '%s{"pane_id":"%s","name":"%s"}' "$sep" "${f##*/name-}" "$(cat "$f")"; sep=","; done
                printf ']}}\n' ;;
  "pane process-info")
    pane="$4"; [ "$3" = "--pane" ] || pane="$3"
    if [ "$pane" = "wA:g0" ]; then echo '{"error":{"code":"pane_not_found","message":"pane not found"}}'; exit 1; fi
    p="$(cat "$S/pi" 2>/dev/null)"
    if [ -n "$p" ] && kill -0 "$p" 2>/dev/null && [ "$pane" = "$(cat "$S/pi-pane" 2>/dev/null)" ]; then
      echo "{\"result\":{\"process_info\":{\"foreground_processes\":[{\"pid\":$p,\"name\":\"pi\",\"argv\":[\"pi\"]}]}}}"
    else echo '{"result":{"process_info":{"foreground_processes":[{"pid":1,"name":"bash","argv":["bash"]}]}}}'; fi ;;
  "pane run")
    [ "$3" = "wA:g0" ] && { echo '{"error":{"code":"pane_not_found","message":"pane wA:g0 not found"}}'; exit 1; }
    case "$4" in
      /telegram-connect) [ -e "$STUB_T/deaf" ] || "$STUB_T/stubs/hold-channel" "$(cat "$S/pi")" ;;
      *) "$STUB_T/stubs/fake-pi" "$3" >/dev/null 2>&1 & p=$!; : >"$STUB_T/pids/$p"; echo "$p" >"$S/pi"; echo "$3" >"$S/pi-pane" ;;
    esac ;;
esac
STUB
# A pi as gna-pi-watch really is (2026-12-12): its session start does NOT take the lock. Its keeper takes a
# lock that is free, dead, or held only by the lock-hold.sh stand-in with no live arm child (lockIsFree,
# lockOwnership), and only while <state>/.pi-helm-pane names its own pane (isRememberedHelmPane). The old
# stand-in took a free lock at session start, which is why this file passed while the heart's arm never
# held the lock.
cat >"$T/stubs/fake-pi" <<'STUB'
#!/usr/bin/env bash
pane=$1; L="$BROKK_MACHINE_STATE_DIR/brokk.lock"; HP="${BROKK_STATE_OVERRIDE:-$YMIR_HOME/state}/.pi-helm-pane"
for _ in $(seq 1200); do
  if [ "$(cat "$HP" 2>/dev/null)" = "$pane" ]; then
    o="$(cat "$L" 2>/dev/null)"; c="$(cat "$L.child" 2>/dev/null)"
    if [ "$o" != "$$" ] && { [ -z "$o" ] || ! kill -0 "$o" 2>/dev/null ||
         { ps -o args= -p "$o" | grep -q 'seat/lock-hold\.sh' && ! { [ -n "$c" ] && kill -0 "$c" 2>/dev/null; }; }; }; then
      echo "$$" >"$L"; awk '{print $22}' "/proc/$$/stat" >"$L.starttime"; rm -f "$L.child"
    fi
  fi
  sleep 0.1
done
STUB
cat >"$T/stubs/hold-channel" <<'STUB'
#!/usr/bin/env bash
mkdir -p "$HOME/.pi/agent/tmp/pi-telegram"
printf '{"profiles":{"default":{"transport":{"pid":%s}}}}\n' "$1" >"$HOME/.pi/agent/tmp/pi-telegram/state.json"
STUB
cat >"$T/stubs/systemctl" <<'STUB'
#!/usr/bin/env bash
echo "systemctl $*" >>"$STUB_T/calls"
case "$*" in
  *"cat ymir-seat-lock.service"*) [ -e "$STUB_T/has-lock-unit" ] ;;
  # the seat-lock unit runs the REAL bin/seat/lock-hold.sh, as its own session; stopping it ends it the way
  # systemd does (the whole group), so its TERM trap releases the lock at once
  *"stop ymir-seat-lock"*)
    h="$(cat "$STUB_T/lockhold" 2>/dev/null)"; rm -f "$STUB_T/lockhold"
    if [ -n "$h" ] && kill -0 "$h" 2>/dev/null; then
      kill $(ps -o pid= --ppid "$h") "$h" 2>/dev/null
      for _ in $(seq 50); do kill -0 "$h" 2>/dev/null || break; sleep 0.1; done
    fi ;;
  *"start --no-block ymir-seat-lock"*)
    [ -e "$STUB_T/has-lock-unit" ] || exit 0
    h="$(cat "$STUB_T/lockhold" 2>/dev/null)"; [ -n "$h" ] && kill -0 "$h" 2>/dev/null && exit 0
    bash -c 'export BROKK_SESSION_PID=$$; exec bash "$0"' "$STUB_ROOT/bin/seat/lock-hold.sh" >/dev/null 2>&1 &
    echo "$!" >"$STUB_T/lockhold"; : >"$STUB_T/pids/$!"
    for _ in $(seq 50); do [ -s "$BROKK_MACHINE_STATE_DIR/brokk.lock" ] && break; sleep 0.1; done ;;
  *is-active*) echo inactive ;;
  *is-enabled*) echo enabled ;;
esac
STUB
cat >"$T/stubs/loginctl" <<'STUB'
#!/usr/bin/env bash
echo "loginctl $*" >>"$STUB_T/calls"
case "$1" in show-user) cat "$STUB_T/linger" 2>/dev/null || echo "Linger=no" ;; enable-linger) echo "Linger=yes" >"$STUB_T/linger" ;; esac
STUB
cat >"$T/stubs/ssh" <<'STUB'
#!/usr/bin/env bash
echo "ssh $*" >>"$STUB_T/calls"
[ -e "$STUB_T/heart-reply" ] || exit 255
cat "$STUB_T/heart-reply"
STUB
cat >"$T/stubs/send" <<'STUB'
#!/usr/bin/env bash
[ -e "$STUB_T/send-fails" ] && exit 1
printf '%s\n' "$1" >>"$STUB_T/sent"
STUB
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/stubs/pi"
chmod +x "$T/stubs"/*
export STUB_T="$T" STUB_ROOT="$ROOT" PATH="$T/stubs:$PATH"

ROLE="$ROOT/bin/fleet/role.sh"; ARM="$ROOT/bin/seat/arm-seat.sh"; WATCH="$ROOT/bin/seat/arm-watch.sh"
fleet() { printf '%s\n' "$1" >"$REG"; }
FLEET_HEART='{"heart":"box","hosts":{"box":{"roles":["heart"]},"other":{"roles":["dev"]}}}'
FLEET_DEV='{"heart":"other","hosts":{"box":{"roles":["dev"]},"other":{"roles":["heart"],"user":"u","tailnet":"other.example"}}}'

# ── 1 · who is the heart ─────────────────────────────────────────────────────
rm -f "$REG"; OUT="$(bash "$ROLE" is-heart)"; t "no fleet file: this machine is the heart" [ $? -eq 0 ]
has "single machine" "no fleet file: the reason is named"
fleet '{"heart":"","hosts":{"box":{"roles":["dev"]}}}'
OUT="$(bash "$ROLE" is-heart)"; t "a fleet of one (installed as dev) is its own heart" [ $? -eq 0 ]
OUT="$(YMIR_ROLE=dev bash "$ROLE" is-heart)"; t "a fleet of one stays heart under the installer's YMIR_ROLE=dev" [ $? -eq 0 ]
fleet "$FLEET_HEART"; OUT="$(bash "$ROLE" is-heart)"; t "role heart: yes" [ $? -eq 0 ]
fleet "$FLEET_DEV"; OUT="$(bash "$ROLE" is-heart)"; t "role dev in a fleet: no" [ $? -eq 1 ]
t "the heart is named" [ "$(bash "$ROLE" heart)" = other ]
fleet '{"hosts":'; OUT="$(bash "$ROLE" is-heart)"; t "an unreadable registry is 'cannot tell', never a guess" [ $? -eq 2 ]

# ── 2 · install by role on a fresh scratch HOME ──────────────────────────────
U="$YMIR_UNIT_DIR"; reset() { rm -rf "$U"; : >"$T/calls"; rm -f "$T/linger"; }

reset; rm -f "$REG"
OUT="$(bash "$ARM" install 2>&1)"; t "no fleet: install succeeds" [ $? -eq 0 ]
t "no fleet: ymir-arm.service runs the pin" grep -q "^ExecStart=/usr/bin/env bash $T/pin/bin/seat/arm-seat.sh run" "$U/ymir-arm.service"
t "no fleet: it restarts on failure, with the limit" bash -c 'grep -q ^Restart=on-failure "$0" && grep -q ^RestartSec=60 "$0" && grep -q ^StartLimitBurst=4 "$0" && grep -q ^WantedBy=default.target "$0"' "$U/ymir-arm.service"
t "no fleet: the herdr server unit is seated" [ -f "$U/herdr-server.service" ]
t "no fleet: the watcher is not written" [ ! -e "$U/ymir-arm-watch.timer" ]
t "no fleet: enabled, never started by the install" bash -c 'grep -q "enable ymir-arm.service" "$0" && ! grep -qE "(start|--now).*ymir-arm.service" "$0"' "$T/calls"
t "no fleet: linger is enabled for the boot" grep -q "loginctl enable-linger" "$T/calls"
has "watcher of the heart does not run on the heart" "no fleet: the watcher says it is skipped"
echo "# the operator's own" >"$U/herdr-server.service"; bash "$ARM" install >/dev/null 2>&1
t "a herdr unit already there is never overwritten" grep -q "operator's own" "$U/herdr-server.service"

OUT="$(bash "$ROOT/bin/engine/units.sh" list --restart 2>&1)"
t "an update never restarts (or raises) the arm" bash -c '! printf "%s\n" "$0" | grep -qx ymir-arm.service' "$OUT"
t "…while the register still owes it here" bash -c 'bash "$0" list --names | grep -qx ymir-arm.service' "$ROOT/bin/engine/units.sh"

reset; fleet "$FLEET_HEART"; OUT="$(bash "$ARM" install 2>&1)"
t "role heart: the arm unit, no watcher" bash -c '[ -f "$0/ymir-arm.service" ] && [ ! -e "$0/ymir-arm-watch.timer" ]' "$U"

fleet "$FLEET_DEV"; : >"$T/calls"; OUT="$(bash "$ARM" install 2>&1)"; t "role dev: install succeeds" [ $? -eq 0 ]
t "role dev: the watcher timer is written and enabled" bash -c 'grep -q ^OnUnitActiveSec=10min "$0/ymir-arm-watch.timer" && grep -q "enable --now ymir-arm-watch.timer" "$1"' "$U" "$T/calls"
t "moved off the heart: the old arm unit is turned off, its file kept" bash -c '[ -f "$0/ymir-arm.service" ] && grep -q "disable --now ymir-arm.service" "$1"' "$U" "$T/calls"
t "role dev: the arm unit is never enabled" bash -c '! grep -q " enable ymir-arm.service" "$0"' "$T/calls"
reset; OUT="$(bash "$ARM" install 2>&1)"
t "role dev on a fresh HOME: no arm unit at all" bash -c '[ ! -e "$0/ymir-arm.service" ] && [ -f "$0/ymir-arm-watch.service" ]' "$U"
OUT="$(bash "$ROOT/bin/engine/units.sh" write ymir-arm 2>&1)"; t "asked for by name, the gate still holds" [ ! -e "$U/ymir-arm.service" ]

reset; fleet '{"hosts":'; OUT="$(bash "$ARM" install 2>&1)"; t "unreadable registry: refused" [ $? -eq 1 ]
t "unreadable registry: nothing written" [ ! -e "$U/ymir-arm.service" ]

# ── 3 · seating ──────────────────────────────────────────────────────────────
LOCK="$BROKK_MACHINE_STATE_DIR/brokk.lock"
channel() { mkdir -p "$HOME/.pi/agent"; echo '{"profiles":{"default":{"botToken":"x","allowedUserId":1}}}' >"$HOME/.pi/agent/telegram.json"; }
HELM_PANE="$YMIR_HOME/state/.pi-helm-pane"; ARM_PANE="$YMIR_HOME/state/.arm.pane"
export YMIR_SEAT_FILE="$T/ymir-seat"; printf 'host=box\nprimary=forseti\n' >"$YMIR_SEAT_FILE"
clear_seat() {
  systemctl --user stop ymir-seat-lock.service
  for f in "$T"/pids/*; do [ -e "$f" ] && kill "$(basename "$f")" 2>/dev/null; done
  rm -rf "$T/pids"/* "$T/herdr"/* "$LOCK" "$LOCK.starttime" "$LOCK.child" "$HELM_PANE" "$ARM_PANE" "$HOME/.pi" "$T/deaf" "$T/has-lock-unit"
  : >"$T/calls"
}
# pi-launcher needs a seat tree (a worktree hides its own): the house under test is a stand-in
export YMIR_ARM_HOUSE="$T/house"; mkdir -p "$YMIR_ARM_HOUSE/.pi/extensions/one"; : >"$YMIR_ARM_HOUSE/.pi/extensions/one/index.ts"
fleet "$FLEET_DEV"; clear_seat; OUT="$(bash "$ARM" ensure 2>&1)"; t "not the heart: a clean skip" [ $? -eq 0 ]
t "not the heart: herdr is never touched" [ ! -s "$T/calls" ]

rm -f "$REG"; clear_seat; channel; : >"$T/has-lock-unit"
OUT="$(bash "$ARM" ensure 2>&1)"; rc=$?; t "heart: the arm is seated" [ $rc -eq 0 ]
PI="$(cat "$T/herdr/pi" 2>/dev/null)"
t "heart: pi holds the lock" [ "$(cat "$LOCK" 2>/dev/null)" = "$PI" ]
t "heart: the arm's pane is named the helm's, which is what lets pi take the lock" [ "$(cat "$HELM_PANE" 2>/dev/null)" = "$(cat "$T/herdr/pi-pane")" ]
t "heart: the stand-in, started again, waits behind the arm" \
  bash -c 'h="$(cat "$0")"; kill -0 "$h" && [ "$(cat "$1")" = "$2" ]' "$T/lockhold" "$LOCK" "$PI"
has "channel connected to pid $PI" "heart: the channel is connected"
t "heart: the lock holder is parked before pi and started again after" bash -c 'grep -nE "stop ymir-seat-lock|pane run|start --no-block ymir-seat-lock" "$0" | head -3 | tr "\n" " " | grep -q "stop ymir-seat-lock.*pane run.*start --no-block"' "$T/calls"
t "heart: the pane runs the launcher of the house" grep -q "house/\.pi/extensions/one" "$XDG_CACHE_HOME/ymir/arm-launch.sh"
# ONE ARM, ONE PANE, ONE NAME (plan 460): both pointers name the live pane, and the pane and its agent are arm:<seat>
AP="$(cat "$T/herdr/pi-pane")"
t "names: .arm.pane names the live arm pane" [ "$(cat "$ARM_PANE" 2>/dev/null)" = "$AP" ]
t "names: .arm.pane and .pi-helm-pane name the same pane" [ "$(cat "$ARM_PANE" 2>/dev/null)" = "$(cat "$HELM_PANE" 2>/dev/null)" ]
t "names: the arm's herdr agent is arm:forseti" [ "$(cat "$T/herdr/name-$AP" 2>/dev/null)" = "arm:forseti" ]
t "names: the arm's pane label is the same name" [ "$(cat "$T/herdr/label-$AP" 2>/dev/null)" = "arm:forseti" ]
OUT="$(bash "$ARM" status 2>&1)"; t "status: whole" [ $? -eq 0 ]
has '"arm:forseti","arm:forseti","'"$AP"'","'"$AP"'","yes"' "status: the name and both pointers agree"
: >"$T/calls"; OUT="$(bash "$ARM" ensure 2>&1)"; has "already seated" "a second run changes nothing"
t "a second run types nothing and parks nothing" bash -c '! grep -qE "pane run|stop ymir-seat-lock" "$0"' "$T/calls"
t "a second run renames nothing that is already named" bash -c '! grep -qE "pane rename|agent rename" "$0"' "$T/calls"
# the measured fault: .arm.pane named w2:pB, a pane gone since a restore, while the helm pointer was right
echo "w2:pB" >"$ARM_PANE"; rm -f "$T/herdr/name-$AP" "$T/herdr/label-$AP"
OUT="$(bash "$ARM" ensure 2>&1)"; has "already seated" "stale pointer: the arm is still whole"
t "stale pointer: .arm.pane is mended to the live pane" [ "$(cat "$ARM_PANE" 2>/dev/null)" = "$AP" ]
t "stale pointer: a name lost to a restore is registered again" [ "$(cat "$T/herdr/name-$AP" 2>/dev/null)" = "arm:forseti" ]

# ── 4 · the watch ────────────────────────────────────────────────────────────
OUT="$(YMIR_ARM_CHECKS=3 bash "$ARM" run 2>&1)"; t "run: a whole arm is watched quietly" [ $? -eq 0 ]
rm -rf "$HOME/.pi/agent/tmp"
OUT="$(YMIR_ARM_CHECKS=1 bash "$ARM" run 2>&1)"; has "channel connected" "run: a lost channel is connected again"
# 2026-12-14: a channel lost UNDER the watch (another poller of the same bot, HTTP 409) is connected again in
# place; the unit never ends on it, so its start limit is never spent
YMIR_ARM_NAP=0.2 timeout 60 bash "$ARM" run >"$T/chan.log" 2>&1 & W=$!
for _ in $(seq 40); do grep -q "watching pid" "$T/chan.log" 2>/dev/null && break; sleep 0.5; done
: >"$T/calls"; rm -rf "$HOME/.pi/agent/tmp"
for _ in $(seq 40); do grep -q "connecting again" "$T/chan.log" && [ -s "$HOME/.pi/agent/tmp/pi-telegram/state.json" ] && break; sleep 0.5; done
OUT="$(cat "$T/chan.log")"
has "connecting again" "run: a channel lost under the watch is connected again in place"
t "run: the unit lives on through a lost channel" kill -0 "$W"
kill "$W" 2>/dev/null; wait "$W" 2>/dev/null
kill "$PI"; rm -f "$LOCK"
# the watcher itself, on an arm that dies under it
OUT="$(YMIR_ARM_CHECKS=1 bash "$ARM" run 2>&1)"; PI2="$(cat "$T/herdr/pi")"
t "run: a dead arm is seated again" [ "$PI2" != "$PI" ]
YMIR_ARM_NAP=1 timeout 60 bash "$ARM" run >"$T/watch.log" 2>&1 & W=$!
for _ in $(seq 40); do grep -q "watching pid" "$T/watch.log" 2>/dev/null && break; sleep 0.5; done
kill "$PI2"; wait "$W"; rc=$?; OUT="$(cat "$T/watch.log")"
t "run: losing the arm ends the unit non-zero (systemd restarts it)" [ $rc -eq 1 ]
has "the arm is lost" "run: the loss is named"
# the heart, 2026-12-12: the arm's workspace stands, its first pane is a ghost, and pi is gone — the arm is seated
# in a fresh tab of that workspace and nothing is ever typed into the ghost (it was: "pane w3T:p1 not found", four
# restarts, then systemd gave up)
kill "$(cat "$T/herdr/pi")" 2>/dev/null; rm -f "$LOCK"; : >"$T/calls"
OUT="$(bash "$ARM" ensure 2>&1)"; rc=$?
t "a ghost first pane: the arm is seated all the same" [ $rc -eq 0 ]
t "a ghost first pane: nothing is run in the ghost" bash -c '! grep -q "pane run wA:g0" "$0"' "$T/calls"
t "a ghost first pane: pi stands in a fresh tab of the arm's workspace" \
  bash -c 'grep -q "tab create --workspace wA" "$0" && grep -q "^wA:p[0-9]" "$1"' "$T/calls" "$T/herdr/pi-pane"
: >"$T/calls"; OUT="$(bash "$ARM" ensure 2>&1)"; has "already seated" "a ghost first pane: the next run finds the live pi pane"

# the heart, 2026-12-12: pi 4038986 stood in the arm's pane with the channel, the stand-in held the lock, and
# every pass of the unit took the reuse path, waited 180 s for a take that never came, failed and restarted.
# The live pi is handed the lock in its own session: no second pi, nothing typed, the channel kept.
reuse_seat() {  # a live pi in the arm's pane with the channel, the lock held by the stand-in, no helm pane named
  clear_seat; channel; : >"$T/has-lock-unit"; : >"$T/herdr/ws"
  herdr pane run wA:p1 'bash launch' >/dev/null; PI="$(cat "$T/herdr/pi")"; "$T/stubs/hold-channel" "$PI"
  systemctl --user start --no-block ymir-seat-lock.service; HOLD="$(cat "$T/lockhold")"; : >"$T/calls"
}
reuse_seat; sleep 0.5
t "reuse: the stand-in holds the lock and the live pi does not take it by itself" [ "$(cat "$LOCK")" = "$HOLD" ]
OUT="$(bash "$ARM" ensure 2>&1)"; rc=$?
t "reuse: a live arm without the lock is seated whole" [ $rc -eq 0 ]
has "handing it the lock" "reuse: the hand-over is named"
t "reuse: the same pi holds the lock (no second pi, no restart)" bash -c '[ "$(cat "$0")" = "$1" ] && kill -0 "$1"' "$LOCK" "$PI"
t "reuse: nothing is typed into the arm's pane" bash -c '! grep -q "pane run" "$0"' "$T/calls"
t "reuse: the channel stays with the same pi" grep -q "\"pid\":$PI" "$HOME/.pi/agent/tmp/pi-telegram/state.json"
t "reuse: the stand-in is parked, then started again behind the arm" \
  bash -c 'grep -n "ymir-seat-lock" "$0" | grep -E "stop|start" | tr "\n" " " | grep -q "stop ymir-seat-lock.*start --no-block"' "$T/calls"
: >"$T/calls"; OUT="$(bash "$ARM" ensure 2>&1)"; has "already seated" "reuse: the next pass finds the arm whole"

reuse_seat; sleep 60 >/dev/null 2>&1 & C=$!; : >"$T/pids/$C"; echo "$C" >"$LOCK.child"
OUT="$(bash "$ARM" ensure 2>&1)"
t "reuse: a stand-in with a live arm child behind it is not taken" [ "$(cat "$LOCK")" = "$HOLD" ]
t "reuse: …and not parked" bash -c '! grep -q "stop ymir-seat-lock" "$0"' "$T/calls"

reuse_seat; systemctl --user stop ymir-seat-lock.service; : >"$T/calls"
sleep 60 >/dev/null 2>&1 & O=$!; : >"$T/pids/$O"; echo "$O" >"$LOCK"; rm -f "$LOCK.starttime"
OUT="$(bash "$ARM" ensure 2>&1)"; t "reuse: a lock another live session holds: the unit fails" [ $? -eq 1 ]
t "reuse: …the lock stays theirs" [ "$(cat "$LOCK")" = "$O" ]
t "reuse: …and nothing is parked or named" bash -c '! grep -q "stop ymir-seat-lock" "$0" && [ ! -e "$1" ]' "$T/calls" "$HELM_PANE"

clear_seat; channel; sleep 60 >/dev/null 2>&1 & O=$!; : >"$T/pids/$O"; "$T/stubs/hold-channel" "$O"
OUT="$(bash "$ARM" ensure 2>&1)"; t "a live foreign channel holder: refused" [ $? -eq 1 ]
has "not taking it" "a live foreign channel holder: named"
t "a live foreign channel holder: no pi is started" [ ! -e "$T/herdr/pi" ]

clear_seat; channel; : >"$T/has-lock-unit"; sleep 60 >/dev/null 2>&1 & O=$!; : >"$T/pids/$O"; echo "$O" >"$LOCK"
OUT="$(bash "$ARM" ensure 2>&1)"; t "a live foreign lock holder: refused" [ $? -eq 1 ]
t "a live foreign lock holder: no pi, the lock stays theirs" bash -c '[ ! -e "$0" ] && [ "$(cat "$1")" = "$2" ]' "$T/herdr/pi" "$LOCK" "$O"
t "a live foreign lock holder: the holder unit is started again" grep -q "start --no-block ymir-seat-lock" "$T/calls"

clear_seat; channel; : >"$T/deaf"
OUT="$(bash "$ARM" ensure 2>&1)"; t "a channel that never connects fails the unit" [ $? -eq 1 ]
t "…after five tries" [ "$(count '/telegram-connect' "$T/calls")" = 5 ]

clear_seat
OUT="$(bash "$ARM" ensure 2>&1)"; t "no channel configured: the arm is seated all the same" [ $? -eq 0 ]
t "no channel configured: nothing is typed to connect" [ "$(count '/telegram-connect' "$T/calls")" = 0 ]
clear_seat

# ── 5 · the outside watcher ──────────────────────────────────────────────────
export YMIR_ARM_WATCH_SEND="$T/stubs/send" YMIR_ARM_WATCH_STATE="$T/watch.state"
GOOD=$'channel=yes\n  "default","42","yes","held by a live session"\n  "/x/brokk.lock","42","yes"'
DOWN=$'channel=yes\n  "default","","no","none — the mouth is free"\n  "/x/brokk.lock","none","no"'
SPLIT=$'channel=yes\n  "default","42","yes","held by a live session"\n  "/x/brokk.lock","77","yes"'
look() { OUT="$(bash "$WATCH" check 2>&1)"; }
sent() { count . "$T/sent"; }

fleet "$FLEET_HEART"; : >"$T/calls"; look; has "does not run on the heart" "watcher: skipped on the heart"
rm -f "$REG"; look; has "single machine" "watcher: skipped on a single machine, and says so"
t "watcher: a skip never reaches out" [ "$(count '^ssh' "$T/calls")" = 0 ]

fleet "$FLEET_DEV"; rm -f "$T/sent" "$T/watch.state"; printf '%s\n' "$GOOD" >"$T/heart-reply"
look; has "ok=yes" "watcher: a whole arm reads ok"
t "watcher: it asks the registry's road" grep -q "u@other.example" "$T/calls"
t "watcher: silent while all is well" [ "$(sent)" = 0 ]
printf '%s\n' "$DOWN" >"$T/heart-reply"
look; t "watcher: one bad check says nothing" [ "$(sent)" = 0 ]
look; t "watcher: the second bad check sends one message" [ "$(sent)" = 1 ]
t "watcher: it names the heart and the reason" grep -q "arm on other is down. no live session holds Telegram" "$T/sent"
look; look; t "watcher: it does not repeat itself" [ "$(sent)" = 1 ]
printf '%s\n' "$GOOD" >"$T/heart-reply"
look; look; t "watcher: one message when it returns" [ "$(sent)" = 2 ]
t "watcher: the return is named" grep -q "arm on other is back" "$T/sent"

printf '%s\n' "$SPLIT" >"$T/heart-reply"; look; printf '%s\n' "$GOOD" >"$T/heart-reply"; look
t "watcher: a single blip is forgotten" [ "$(sent)" = 2 ]
rm -f "$T/heart-reply"; : >"$T/send-fails"; look; look; t "watcher: an unsent alert fails the run" bash -c '! bash "$0" check >/dev/null 2>&1' "$WATCH"
rm -f "$T/send-fails"; look; t "watcher: and is sent at the next check" [ "$(sent)" = 3 ]
t "watcher: unreachable is named" grep -q "cannot be reached" "$T/sent"
printf '%s\n' "$GOOD" >"$T/heart-reply"; : >"$T/send-fails"; look; rm -f "$T/send-fails"; look
t "watcher: an unsent return is sent later" [ "$(sent)" = 4 ]
printf 'channel=no\n  "absent","","nothing holds the mouth"\n  "/x/brokk.lock","42","yes"\n' >"$T/heart-reply"
look; has "ok=yes" "watcher: a heart with no channel is judged by its lock"

# the remote command itself, run here against real doors: its three lines must parse
cat >"$T/stubs/ssh" <<'STUB'
#!/usr/bin/env bash
YMIR_RUNTIME_DIR="$STUB_ROOT" bash -c "${!#}"
STUB
rm -f "$REG"; fleet "$FLEET_DEV"; clear_seat; channel; sleep 60 >/dev/null 2>&1 & O=$!; : >"$T/pids/$O"
"$T/stubs/hold-channel" "$O"; echo "$O" >"$LOCK"
OUT="$(STUB_ROOT="$ROOT" bash "$WATCH" check 2>&1)"; has "ok=yes" "watcher: the real doors on the far side parse as whole"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
