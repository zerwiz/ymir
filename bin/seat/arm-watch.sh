#!/usr/bin/env bash
# arm-watch.sh — the OUTSIDE watcher of the heart's arm (plan 392 rule 5: it never runs on the heart).
#
#   bin/seat/arm-watch.sh check    one look (the timer's ExecStart): silent while all is well
#   bin/seat/arm-watch.sh test     send a test message by the same road an alert takes
#
# One message after TWO bad checks in a row, one when the arm is back; a message that could not be
# sent is tried again at the next check. "Whole" means a live session holds the heart's lock and, where
# the heart has a channel configured, that same session holds the channel.
#
# On the heart it skips and says so. A single machine is its own heart, so nothing can watch it from
# outside: it skips and says that too.
#
# The look is one ssh call to the heart (from the fleet registry: user@tailnet, else the host name) that
# runs the heart's own read doors in its pinned runtime. The message goes from THIS machine's own pi
# Telegram bot, so it does not depend on the heart; without one, through bin/notify/send.sh.
#
# Env (all optional):
#   YMIR_HEART_SSH          the ssh target of the heart
#   YMIR_ARM_WATCH_STATE    the state file   (default: ${XDG_STATE_HOME:-~/.local/state}/ymir/arm-watch.state)
#   YMIR_ARM_WATCH_SEND     a command that sends its one argument (default: the road above)
#   YMIR_PI_HOME            pi's home        (default: ~/.pi)
#
# Exit: 0 looked, or a clean skip · 1 a message could not be sent · 2 usage or no way to tell.
set -u
VERSION="1.0.0"
case "${1:-check}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  check|test) ;;
  *) printf 'error: unknown command %s\nhelp: arm-watch.sh check|test\n' "$1" >&2; exit 2 ;;
esac
SCRIPT_DIR="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR
REGISTRY="${YMIR_FLEET_REGISTRY:-$HOME_DIR/hodd/data/fleet.json}"
STATE="${YMIR_ARM_WATCH_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir/arm-watch.state}"
PI_HOME="${YMIR_PI_HOME:-$HOME/.pi}"
ME="${YMIR_HOST:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}"

say() { printf 'arm-watch: %s\n' "$*"; }

out="$(bash "$ROOT/bin/fleet/role.sh" is-heart 2>/dev/null)"; rc=$?
why="${out#*$'\t'}"
case "$rc" in
  0) case "$why" in
       *"single machine"*|*"fleet of one"*) say "skip — a single machine is its own heart; no other machine can watch it ($why)" ;;
       *) say "skip — this machine is the heart, and the watcher of the heart does not run on the heart" ;;
     esac
     exit 0 ;;
  1) ;;
  *) say "cannot tell whether this is the heart: ${why:-bin/fleet/role.sh did not answer}"; exit 2 ;;
esac
HEART="$(bash "$ROOT/bin/fleet/role.sh" heart 2>/dev/null)"
[ -n "$HEART" ] || { say "skip — the fleet registry names no heart to watch"; exit 0; }

send() {  # <text>
  if [ -n "${YMIR_ARM_WATCH_SEND:-}" ]; then "$YMIR_ARM_WATCH_SEND" "$1"; return; fi
  if [ -s "$PI_HOME/agent/telegram.json" ]; then
    CONF="$PI_HOME/agent/telegram.json" TEXT="$1" PROFILE="${YMIR_TELEGRAM_PROFILE:-default}" python3 - <<'PY'
import json, os, sys, urllib.parse, urllib.request
try:
    p = json.load(open(os.environ["CONF"]))["profiles"][os.environ["PROFILE"]]
    data = urllib.parse.urlencode({"chat_id": p["allowedUserId"], "text": os.environ["TEXT"]}).encode()
    base = os.environ.get("TELEGRAM_API_BASE", "https://api.telegram.org")
    with urllib.request.urlopen(f"{base}/bot{p['botToken']}/sendMessage", data, timeout=20) as r:
        sys.exit(0 if json.load(r).get("ok") else 1)
except Exception as e:  # never print the URL: it carries the token
    print("arm-watch: send failed:", type(e).__name__)
    sys.exit(1)
PY
    return
  fi
  bash "$ROOT/bin/notify/send.sh" --source arm-watch --severity HIGH --message "$1" >/dev/null
}

if [ "${1:-check}" = test ]; then
  send "$ME: test. I watch the arm on $HEART and write only when it breaks or comes back." ||
    { say "test NOT sent"; exit 1; }
  say "test sent"; exit 0
fi

target() {
  [ -n "${YMIR_HEART_SSH:-}" ] && { printf '%s' "$YMIR_HEART_SSH"; return; }
  python3 - "$REGISTRY" "$HEART" <<'PY'
import json, sys
h = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
print(f"{h['user']}@{h['tailnet']}" if h.get("user") and h.get("tailnet") else sys.argv[2], end="")
PY
}

# run on the heart: three lines — is a channel configured, who holds it, who holds the lock
REMOTE='d="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
if [ -s "${YMIR_PI_HOME:-$HOME/.pi}/agent/telegram.json" ]; then echo channel=yes; else echo channel=no; fi
bash "$d/bin/notify/telegram-transport.sh" status | tail -n 1
bash "$d/bin/seat/lock-hold.sh" --status | tail -n 1'

check() {  # sets WHY; 0 whole · 1 not
  local reply rc channel="" tg="" lock="" tg_pid tg_alive lock_pid lock_alive
  reply="$(timeout 90 ssh -o BatchMode=yes -o ConnectTimeout=20 "$(target)" "bash -c $(printf '%q' "$REMOTE")" 2>/dev/null)"; rc=$?
  [ "$rc" = 124 ] && { WHY="the heart did not answer in 90 s"; return 1; }
  { read -r channel; read -r tg; read -r lock; } <<<"$reply"
  IFS='"' read -r _ _ _ tg_pid _ tg_alive _ <<<"$tg"
  IFS='"' read -r _ _ _ lock_pid _ lock_alive _ <<<"$lock"
  if [ "$rc" != 0 ] || [ -z "$lock_alive" ] || { [ "$channel" = channel=yes ] && [ -z "$tg_alive" ]; }; then
    WHY="the heart cannot be reached or its status tools failed"; return 1
  fi
  if [ "$channel" = channel=yes ]; then
    [ "$tg_alive" = yes ] || { WHY="no live session holds Telegram"; return 1; }
    [ "$lock_alive" = yes ] && [ "$lock_pid" = "$tg_pid" ] ||
      { WHY="the session on Telegram does not hold the arm lock"; return 1; }
  else
    [ "$lock_alive" = yes ] || { WHY="no live session holds the arm lock"; return 1; }
  fi
  WHY=ok
}

bad=0; alerted=0
if [ -r "$STATE" ]; then read -r bad alerted <"$STATE" || true; fi
case "$bad" in ''|*[!0-9]*) bad=0 ;; esac
[ "$alerted" = 1 ] || alerted=0

check; ok=$?
say "heart=$HEART ok=$([ "$ok" = 0 ] && echo yes || echo no) reason=$WHY bad_before=$bad"
status=0
if [ "$ok" = 0 ]; then
  if [ "$alerted" = 1 ] && ! send "$ME: the arm on $HEART is back."; then
    status=1   # keep the state; say it next time
  else
    bad=0; alerted=0
  fi
else
  bad=$((bad+1))
  if [ "$bad" -ge 2 ] && [ "$alerted" = 0 ]; then
    if send "$ME: the arm on $HEART is down. $WHY."; then alerted=1; else status=1; fi
  fi
fi
mkdir -p "$(dirname "$STATE")" && printf '%s %s\n' "$bad" "$alerted" >"$STATE"
exit "$status"
