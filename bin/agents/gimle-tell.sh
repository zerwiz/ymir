#!/usr/bin/env bash
# gimle-tell.sh — hand one line to the Gimlé desk agent: the operator's pi in the drawer of his desk page.
#
# The desk (the Gimlé kit, desk/pi_pane.py) runs the operator's pi, one session per handle, and drains an inbox
# every two seconds: each line it finds is handed to the session it names, resumed when it is not running. This
# door only APPENDS one JSON line to that inbox — {"ts","from","to","text"} — and refuses when the desk has not
# drained it in the last 30 seconds, so a line is never "handed" to a desk that is down.
#
#   gimle-tell.sh [--from <who>] <handle|-> "<line>"    hand a line to gimle:<handle> (- = the default session)
#   gimle-tell.sh --dry-run [--from <who>] <handle|-> "<line>"
#   gimle-tell.sh --list                                the sessions the desk knows, by handle
#
#   GIMLE_PI_HOME   the desk's pi home: handles.json, inbox.jsonl, inbox.alive  (default ~/.local/state/gimle-pi)
#
# Exit: 0 handed · 2 usage · 3 the desk is not draining its inbox · 64 refused before anything was written.
set -uo pipefail

PIHOME="${GIMLE_PI_HOME:-$HOME/.local/state/gimle-pi}"
ALIVE_SECONDS="${GIMLE_PI_ALIVE_SECONDS:-30}"
FROM="${YMIR_MSG_FROM:-script tell}"
DRY=0

die() { printf 'gimle-tell: %s\n' "$1" >&2; exit "${2:-2}"; }

desk_alive() {
  [ -f "$PIHOME/inbox.alive" ] || return 1
  local age=$(( $(date +%s) - $(stat -c %Y "$PIHOME/inbox.alive" 2>/dev/null || echo 0) ))
  [ "$age" -le "$ALIVE_SECONDS" ]
}

list() {
  printf 'gimle{handle,session}:\n'
  [ -r "$PIHOME/handles.json" ] || return 0
  python3 - "$PIHOME/handles.json" <<'PY'
import json, os, sys
try: d = json.load(open(sys.argv[1]))
except Exception: sys.exit(0)
default = d.get("default", "")
for h, f in d.items():
    if h != "default":
        print(f'  gimle:{h},"{os.path.basename(f)}{" (default)" if h == default else ""}"')
PY
}

while [ $# -gt 0 ]; do
  case "$1" in
    --list) list; exit 0 ;;
    --from) [ -n "${2:-}" ] || die "--from needs a name"; FROM="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --) shift; break ;;
    -) break ;;            # the default session, not a flag
    -*) die "unknown flag $1 (see --help)" ;;
    *) break ;;
  esac
done
[ $# -ge 2 ] || die 'usage: gimle-tell.sh [--from <who>] <handle|-> "<line>"'
to="$1"; shift
[ "$to" = "-" ] && to=""
line="$*"
case "$to" in *[!0-9A-Za-z_-]*) die "a handle is letters and digits ('$to' is not)" 64 ;; esac
case "$line" in *$'\n'*) die "one line only — put a long message in a letter file and tell its path" 64 ;; esac
case "$line" in *$'\e'*) die "refusing a line carrying an escape sequence" 64 ;; esac
[ -n "${line//[[:space:]]/}" ] || die "no line to hand" 64

desk_alive || die "the desk is not draining its inbox ($PIHOME/inbox.alive is missing or older than ${ALIVE_SECONDS}s) — nothing was handed" 3
if [ "$DRY" = 1 ]; then
  printf 'gimle-tell: dry run — would hand to gimle%s: [from %s] %s\n' "${to:+:$to}" "$FROM" "$line"
  exit 0
fi
python3 - "$PIHOME/inbox.jsonl" "$FROM" "$to" "$line" <<'PY' || die "the inbox did not take the line" 1
import json, os, sys, time
path, sender, to, text = sys.argv[1:5]
line = (json.dumps({"ts": int(time.time()), "from": sender, "to": to, "text": " ".join(text.split())}) + "\n").encode()
fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
try:
    os.write(fd, line)          # one write of one line: appends from two callers never interleave
finally:
    os.close(fd)
PY
printf 'gimle-tell: HANDED to gimle%s — the desk hands it to the session within seconds\n' "${to:+:$to}"
