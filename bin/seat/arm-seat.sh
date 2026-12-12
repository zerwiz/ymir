#!/usr/bin/env bash
# arm-seat.sh — the arm comes back by itself: seat the primary agent on the HEART (plan 392 step 1).
#
#   bin/seat/arm-seat.sh run        seat the arm, then watch it; exit 1 when it is lost (the unit's ExecStart)
#   bin/seat/arm-seat.sh ensure     one pass: seat pi in herdr, give it the lock, connect the channel
#   bin/seat/arm-seat.sh status     what stands now; exit 0 only when the arm is whole
#   bin/seat/arm-seat.sh install    seat the units this machine's side of the fleet owes (the installer's step)
#
# "The heart" is whatever `bin/fleet/role.sh is-heart` says; a machine with no fleet is its own heart.
# Off the heart `run` and `ensure` seat nothing and exit 0, so a stray unit never raises a second arm.
# `install` writes the unit `ymir-arm` on the heart, or the outside watcher `ymir-arm-watch`
# (bin/seat/arm-watch.sh) everywhere else, through the one unit writer (bin/engine/units.sh).
#
# What it never does: start a second pi while one stands in the arm's pane, take the channel from a
# live session, take the session lock from a live holder, or kill anything.
#
# The arm is a pi pane in the herdr workspace labelled "arm", started by bin/seat/pi-launcher.sh. The
# seat-lock holder unit, where a machine has one (bin/seat/lock-hold.sh), is stopped while the new pi
# takes the lock and started again afterwards: it waits behind the arm and takes over if the arm ends.
# The channel is pi's Telegram seat; a machine with no channel configured seats the arm without one.
#
# Env (all optional):
#   YMIR_ARM_HOUSE        the tree pi is seated in          (default: the tree this script runs from)
#   YMIR_ARM_WORKSPACE    the herdr workspace label         (default: arm)
#   YMIR_SEAT_LOCK_UNIT   the seat-lock holder unit         (default: ymir-seat-lock.service)
#   YMIR_PI_HOME          pi's home                         (default: ~/.pi)
#   YMIR_ARM_NAP          override every wait, in seconds   (tests)
#   YMIR_ARM_CHECKS       stop watching after N checks      (tests; default: watch for ever)
#
# Exit: 0 the arm is whole, or a clean skip · 1 it is not · 2 usage.
set -u
VERSION="1.0.0"
case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
SCRIPT_DIR="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
# a user unit's PATH is bare; the harness and the desk are installed in the user's own bins
export PATH="$PATH:$HOME/.local/bin:$HOME/.pi/agent/bin:$HOME/.bun/bin:$HOME/.npm-global/bin:/usr/local/bin:/usr/bin:/bin"

HOUSE="${YMIR_ARM_HOUSE:-$ROOT}"
LABEL="${YMIR_ARM_WORKSPACE:-arm}"
LOCK_UNIT="${YMIR_SEAT_LOCK_UNIT:-ymir-seat-lock.service}"
PI_HOME="${YMIR_PI_HOME:-$HOME/.pi}"
LAUNCH="${XDG_CACHE_HOME:-$HOME/.cache}/ymir/arm-launch.sh"

say() { printf 'ymir-arm: %s\n' "$*"; }
nap() { sleep "${YMIR_ARM_NAP:-$1}"; }

heart_verdict() {  # sets HEART_RC (0 yes · 1 no · 2 unknown) and HEART_WHY
  local out
  out="$(bash "$ROOT/bin/fleet/role.sh" is-heart 2>/dev/null)"; HEART_RC=$?
  HEART_WHY="${out#*$'\t'}"
  [ -n "$HEART_WHY" ] || HEART_WHY="bin/fleet/role.sh did not answer"
}

# ── what stands ──────────────────────────────────────────────────────────────
channel_configured() { [ -s "$PI_HOME/agent/telegram.json" ]; }

holder() {  # the pid of the live channel holder, or nothing
  bash "$ROOT/bin/notify/telegram-transport.sh" status 2>/dev/null |
    awk -F'"' '/^ *"/ && $6=="yes" {print $4}'
}

lock_owner() {  # the pid of the live session-lock owner, or nothing
  bash "$ROOT/bin/seat/lock-hold.sh" --status 2>/dev/null |
    awk -F'"' '/^ *"/ && $6=="yes" {print $4}'
}

arm_ws() {  # the arm's workspace id, or nothing
  herdr workspace list 2>/dev/null | LABEL="$LABEL" python3 -c 'import json,os,sys
for w in json.load(sys.stdin)["result"]["workspaces"]:
    if w["label"]==os.environ["LABEL"]: print(w["workspace_id"]); break' 2>/dev/null
}

# THE ARM'S PANE IS ONE THAT LIVES, AND HOLDS PI (2026-12-12). This read the FIRST pane herdr listed
# in the workspace. After a herdr restart the server restores panes from its snapshot with no terminal
# behind them: on the heart `w3T:p1` was listed (an old pi session) and every verb on it answered
# `pane_not_found`, so the unit tried to seat pi in a ghost four times and gave up. A pane counts only
# when `process-info` answers for it and pi stands in its foreground; a ghost or a stranger's shell is
# never chosen, and `ensure` opens a fresh tab instead.
arm_pane() {  # the first LIVE pane of the arm's workspace with pi in its foreground, or nothing
  local ws id
  ws="$(arm_ws)"
  [ -n "$ws" ] || return 0
  for id in $(herdr pane list --workspace "$ws" 2>/dev/null | python3 -c 'import json,sys
for p in json.load(sys.stdin)["result"]["panes"]: print(p["pane_id"])' 2>/dev/null); do
    [ -n "$(pane_pi "$id")" ] && { printf '%s\n' "$id"; return 0; }
  done
  return 0
}

pane_pi() {  # <pane> — the pid of pi in that pane's foreground, or nothing
  [ -n "$1" ] || return 0
  herdr pane process-info --pane "$1" 2>/dev/null | python3 -c 'import json,os,sys
for p in json.load(sys.stdin)["result"]["process_info"]["foreground_processes"]:
    argv=p.get("argv") or [""]
    if "pi" in (p.get("name"), os.path.basename(argv[0])): print(p["pid"]); break' 2>/dev/null
}

# ── seat ─────────────────────────────────────────────────────────────────────
RESTORE_LOCK=0
restore_lock_unit() {
  [ "$RESTORE_LOCK" = 1 ] || return 0
  RESTORE_LOCK=0
  systemctl --user start --no-block "$LOCK_UNIT" || say "WARNING: could not start $LOCK_UNIT again"
}

park_lock_unit() {  # stop the holder so the new session can take the lock
  command -v systemctl >/dev/null 2>&1 || return 0
  systemctl --user cat "$LOCK_UNIT" >/dev/null 2>&1 || return 0
  RESTORE_LOCK=1
  trap restore_lock_unit EXIT
  systemctl --user stop "$LOCK_UNIT"
}

ensure() {
  local c pane pid h owner
  for c in herdr python3; do   # pi is found by the shell of its pane, never by this unit
    command -v "$c" >/dev/null 2>&1 || { say "$c is not installed — the arm cannot be seated"; return 1; }
  done
  for _ in $(seq 60); do
    herdr status server 2>/dev/null | grep -q 'status: running' && break; nap 2
  done
  herdr status server 2>/dev/null | grep -q 'status: running' || { say "herdr is not running"; return 1; }

  pane="$(arm_pane)"; pid="$(pane_pi "$pane")"
  h="$(holder)"
  if [ -n "$h" ] && [ "$h" != "$pid" ]; then
    say "the channel is held by another live session (pid $h); not taking it"; return 1
  fi

  if [ -n "$pid" ] && [ "$(lock_owner)" = "$pid" ] && { ! channel_configured || [ "$h" = "$pid" ]; }; then
    say "already seated: pid $pid holds the lock$(channel_configured && printf ' and the channel')"; return 0
  fi

  if [ -z "$pid" ]; then
    # No live pane holds pi: open a FRESH one — a new tab in the arm's workspace, or the workspace
    # itself — and never type into a ghost or into a shell someone else stands in.
    local ws made=""
    ws="$(arm_ws)"
    if [ -n "$ws" ]; then
      pane="$(herdr tab create --workspace "$ws" --cwd "$HOUSE" 2>/dev/null |
        python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["root_pane"]["pane_id"])' 2>/dev/null)"
    else
      pane="$(herdr workspace create --cwd "$HOUSE" --label "$LABEL" --no-focus 2>/dev/null |
        python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["root_pane"]["pane_id"])' 2>/dev/null)"
    fi
    made="$pane"
    [ -n "$pane" ] || { say "no pane to seat pi in (herdr would not open a tab in ${ws:-a new arm workspace})"; return 1; }
    # the lock is taken once, at session start: it must be free before pi starts
    park_lock_unit
    owner="$(lock_owner)"
    if [ -n "$owner" ]; then
      say "the session lock is held by another live session (pid $owner); no second arm is started"
      restore_lock_unit; return 1
    fi
    mkdir -p "$(dirname "$LAUNCH")"
    bash "$ROOT/bin/seat/pi-launcher.sh" write "$HOUSE" "$LAUNCH" >/dev/null ||
      { say "the launcher refused"; restore_lock_unit; return 1; }
    herdr pane run "$pane" "bash $(printf '%q' "$LAUNCH")" >/dev/null
    for _ in $(seq 60); do pid="$(pane_pi "$pane")"; [ -n "$pid" ] && break; nap 2; done
  fi
  if [ -z "$pid" ]; then
    say "pi did not start in ${pane:-no pane}"
    # a tab this pass opened and could not seat is closed, so a failing restart never piles up tabs
    [ -n "${made:-}" ] && herdr pane close "$made" >/dev/null 2>&1
    restore_lock_unit; return 1
  fi
  say "pi is up (pid $pid, pane $pane); waiting for its start-up to finish"
  for _ in $(seq 36); do [ "$(lock_owner)" = "$pid" ] && break; nap 5; done
  if [ "$(lock_owner)" = "$pid" ]; then say "the arm holds the lock"
  else say "WARNING: the arm did not take the lock (owner: $(lock_owner))"; fi
  restore_lock_unit

  if channel_configured; then
    [ "$(holder)" = "$pid" ] || nap 20   # let the session settle before it is spoken to
    for try in 1 2 3 4 5; do
      h="$(holder)"
      [ "$h" = "$pid" ] && break
      [ -n "$h" ] && { say "another session took the channel (pid $h)"; return 1; }
      say "connecting the channel (try $try)"
      herdr pane run "$pane" "/telegram-connect" >/dev/null
      nap 30
    done
    [ "$(holder)" = "$pid" ] || { say "pi runs but the channel did not connect"; return 1; }
    say "channel connected to pid $pid"
  else
    say "no channel is configured on this machine — the arm is seated without one"
  fi
  [ "$(lock_owner)" = "$pid" ] || { say "but pid $pid does not hold the lock"; return 1; }
}

# Watch the seated arm. Only what a re-seat can mend ends the watch: the pi process gone, or a free
# channel the arm lost. A channel or lock that another live session holds is theirs: it is named once
# and left alone (the outside watcher reports it).
watch_arm() {
  local pane pid h now gone=0 mute=0 told="" note n=0
  pane="$(arm_pane)"; pid="$(pane_pi "$pane")"
  [ -n "$pid" ] || { say "no arm to watch"; return 1; }
  say "watching pid $pid in pane $pane"
  while :; do
    [ -n "${YMIR_ARM_CHECKS:-}" ] && [ "$n" -ge "$YMIR_ARM_CHECKS" ] && return 0
    n=$((n+1)); nap 30; note=""
    now="$(pane_pi "$pane")"
    if [ "$now" != "$pid" ]; then
      gone=$((gone+1))
      [ "$gone" -ge 2 ] && { say "the arm is lost: pid $pid no longer stands in pane $pane"; return 1; }
      continue
    fi
    gone=0
    if channel_configured; then
      h="$(holder)"
      if [ -z "$h" ]; then
        mute=$((mute+1))
        [ "$mute" -ge 3 ] && { say "the arm is lost: nothing holds the channel"; return 1; }
      else
        mute=0
        [ "$h" = "$pid" ] || note="another session holds the channel (pid $h)"
      fi
    fi
    h="$(lock_owner)"
    [ "$h" = "$pid" ] || note="${note:+$note; }the arm does not hold the lock (owner: ${h:-none})"
    [ -n "$note" ] && [ "$note" != "$told" ] && say "WARNING: $note"
    told="$note"
  done
}

status() {
  local pane pid h o ok=no heart=unknown channel="not configured"
  heart_verdict
  case "$HEART_RC" in 0) heart=yes ;; 1) heart=no ;; esac
  pane="$(arm_pane)"; pid="$(pane_pi "$pane")"; h="$(holder)"; o="$(lock_owner)"
  channel_configured && channel="${h:-none}"
  [ -n "$pid" ] && [ "$o" = "$pid" ] && { ! channel_configured || [ "$h" = "$pid" ]; } && ok=yes
  printf 'arm[1]{heart,pane,pi_pid,lock_owner,channel_holder,whole}:\n  "%s","%s","%s","%s","%s","%s"\n' \
    "$heart" "${pane:-none}" "${pid:-none}" "${o:-none}" "$channel" "$ok"
  [ "$ok" = yes ]
}

# ── install ──────────────────────────────────────────────────────────────────
install_units() {
  local udir out user c
  udir="${YMIR_UNIT_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}"
  command -v systemctl >/dev/null 2>&1 || { say "skip — no user service manager on this host"; return 0; }
  heart_verdict
  [ "$HEART_RC" = 2 ] && { say "nothing seated — $HEART_WHY"; return 1; }
  # the writer seats the side this machine is on and turns the other side's unit off
  out="$(bash "$ROOT/bin/engine/units.sh" write ymir-arm ymir-arm-watch 2>&1)" ||
    { printf '%s\n' "$out" >&2; say "the units could not be written"; return 1; }
  if [ "$HEART_RC" = 1 ]; then
    systemctl --user daemon-reload
    systemctl --user enable --now ymir-arm-watch.timer >/dev/null || { say "ymir-arm-watch.timer could not be enabled"; return 1; }
    say "this machine watches the heart's arm (ymir-arm-watch.timer, every 10 minutes) — $HEART_WHY"
    return 0
  fi
  say "this machine is the heart — $HEART_WHY"
  say "the outside watcher is skipped here: the watcher of the heart does not run on the heart"
  for c in herdr pi; do
    command -v "$c" >/dev/null 2>&1 || { say "$c is not installed — ymir-arm.service is written but not enabled"; return 1; }
  done
  mkdir -p "$udir"
  if [ ! -e "$udir/herdr-server.service" ]; then
    . "$SCRIPT_DIR/herdr-unit-lib.sh" && herdr_server_unit_write "$udir" || { say "herdr-server.service could not be written"; return 1; }
  fi
  systemctl --user daemon-reload
  systemctl --user enable herdr-server.service >/dev/null || say "WARNING: herdr-server.service could not be enabled"
  # enabled, never started here: an install runs inside a live session, which holds the lock
  systemctl --user enable ymir-arm.service >/dev/null || { say "ymir-arm.service could not be enabled"; return 1; }
  if command -v loginctl >/dev/null 2>&1; then
    user="${USER:-$(id -un)}"
    if [ "$(loginctl show-user "$user" -p Linger 2>/dev/null)" != "Linger=yes" ]; then
      loginctl enable-linger "$user" >/dev/null 2>&1 ||
        { say "Linger is off, so the arm waits for a login; remedy: sudo loginctl enable-linger $user"; return 1; }
      say "Linger enabled for $user — the arm rises at boot with nobody logged in"
    fi
  fi
  say "ymir-arm.service is enabled; it rises at the next boot (now: systemctl --user start ymir-arm.service)"
}

case "$1" in
  ensure|run)
    heart_verdict
    if [ "$HEART_RC" = 1 ]; then say "skip — not the heart ($HEART_WHY)"; exit 0; fi
    [ "$HEART_RC" = 0 ] || { say "cannot tell whether this is the heart — $HEART_WHY"; exit 1; }
    ensure || exit 1
    [ "$1" = run ] || exit 0
    watch_arm; exit $? ;;
  status) status; exit $? ;;
  install) install_units; exit $? ;;
  *) printf 'error: unknown command %s\nhelp: arm-seat.sh run|ensure|status|install\n' "$1" >&2; exit 2 ;;
esac
