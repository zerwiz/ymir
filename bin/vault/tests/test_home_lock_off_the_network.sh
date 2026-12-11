#!/usr/bin/env bash
# test_home_lock_off_the_network.sh — the home's writer lock is taken for LOCAL work only. A fetch or a push
# that hangs (an unreachable GitHub) must never hold a seat's write behind it: on the heart the off-site push
# held it for 20.2 s, the canary's write timed out and was queued, and the door logged BrokenPipeError (the
# judge's item on pull request 1042).
#
#   bash bin/vault/tests/test_home_lock_off_the_network.sh
# Exit: 0 every case holds · 1 a case failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/vault/home-sync.sh"
CLOCK="$ROOT/bin/vault/home-sync-clock.sh"
T="$(mktemp -d)"
LISTENER=""
trap 'kill "$LISTENER" 2>/dev/null || true; rm -rf "$T"' EXIT
rc=0
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; rc=1; }
who() { git -C "$1" config user.name tester; git -C "$1" config user.email tester@example.org; git -C "$1" config commit.gpgsign false; }

git init -q --bare -b main "$T/remote.git"
git clone -q "$T/remote.git" "$T/home" 2>/dev/null; who "$T/home"
mkdir -p "$T/home/hodd"
printf 'one\n' >"$T/home/hodd/note.md"
git -C "$T/home" add hodd/note.md
git -C "$T/home" commit -qm base
git -C "$T/home" push -q origin HEAD:main
LOCK="$(git -C "$T/home" rev-parse --absolute-git-dir)/ymir-home-door.lock"

# A listener that ACCEPTS and never answers: git waits on it, as it waits on a GitHub that is not there.
: >"$T/conns"
python3 - "$T" <<'PY' &
import pathlib, socket, sys
where = pathlib.Path(sys.argv[1])
sock = socket.socket()
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind(("127.0.0.1", 0))
sock.listen(16)
sock.settimeout(300)
(where / "port").write_text(str(sock.getsockname()[1]))
held = []
while True:
    try:
        connection, _ = sock.accept()
    except (socket.timeout, OSError):
        break
    with open(where / "conns", "a") as seen:
        seen.write("x\n")
    held.append(connection)          # held open, never answered
PY
LISTENER=$!
for _ in $(seq 100); do [ -s "$T/port" ] && break; sleep 0.1; done
PORT="$(cat "$T/port" 2>/dev/null || true)"
[ -n "$PORT" ] || { echo "test_home_lock_off_the_network: no hanging listener" >&2; exit 1; }
git -C "$T/home" remote set-url origin "http://127.0.0.1:$PORT/home.git"

# hangs <what> <command…> — start the command, wait until it is in the network, and see if the lock is free.
hangs() {
  local what="$1"; shift
  local before; before="$(wc -l <"$T/conns")"
  "$@" >"$T/out" 2>&1 &
  local pid=$!
  local reached=0
  for _ in $(seq 200); do
    [ "$(wc -l <"$T/conns")" -gt "$before" ] && { reached=1; break; }
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  if [ "$reached" = 0 ]; then
    bad "$what never reached the network: $(tail -2 "$T/out")"
  elif ( exec 9>>"$LOCK"; flock -w 5 9 ); then
    ok "the lock is free while $what waits in the network"
  else
    bad "$what held the home's writer lock across the network"
  fi
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

echo "test_home_lock_off_the_network"
hangs "the heart's off-site push (home-sync.sh push)" env YMIR_HOME="$T/home" bash "$DOOR" push

printf 'half written\n' >>"$T/home/hodd/note.md"
hangs "a ship (home-sync.sh ship)" env YMIR_HOME="$T/home" HOME_SYNC_TRIES=1 bash "$DOOR" ship "a change" hodd/note.md
git -C "$T/home" checkout -q -- hodd/note.md

# the clock is the heart's own writer: its pull and its push are network, and the lock is for the merge only
hangs "the hourly clock's pull (home-sync-clock.sh)" env YMIR_HOME="$T/home" YMIR_HOST=probe-heart \
  YMIR_HEART=probe-heart YMIR_HOME_DOOR=1 bash "$CLOCK"
exit "$rc"
