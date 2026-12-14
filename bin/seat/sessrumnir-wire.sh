#!/usr/bin/env bash
# sessrumnir-wire.sh — the seat wire: talk to a Sessrúmnir seat, and read its last answer.
#
# Sessrúmnir is the desktop seat over the pi and omp agents. The RUNNING app serves its
# session door: a Unix socket in its own config folder, readable by its user alone, where a
# line is posted into a named session and read back (plan 231: a voice or an agent reaches
# a session someone opened by hand). With no socket, the headless web shell's bridge
# (`POST /api/<channel>`) is tried as before.
#
#   sessrumnir-wire.sh seats                     every running session (with the bridge: every seat)
#   sessrumnir-wire.sh send <session> [--from "<who>"] <line>   one stamped line into that session
#   sessrumnir-wire.sh read [<session>] [--chars N]  the last answer it gave
#   sessrumnir-wire.sh status                    is the app answering at all
#   sessrumnir-wire.sh --self-test               prove the verbs against fixtures
#
# A session is named by its name, its id, or its workspace's name; `active` is the bridge's.
# EVERY LINE IS STAMPED with who sent it (bin/agents/msg-origin.sh; --from or YMIR_MSG_FROM).
#
# THE APP IS THE AUTHORITY, AND ITS SILENCE IS SAID PLAINLY. When nothing answers this door
# refuses with the address it tried. It never reports a line as sent when nobody received it.
#
# Env: SESSRUMNIR_DOOR (the socket; default ~/.config/sessrumnir/session-door.sock) ·
# SESSRUMNIR_BRIDGE / SESSRUMNIR_PORT (the web shell, default loopback 3890).
#
# Exit: 0 done · 3 nothing is answering · 2 usage · 1 the door itself failed.
set -u
VERSION="1.1.0"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
# The seat wire is Ymir's; the shell it raises is the app's, found wherever the app is (the split, 2026-11-19).
RAISER="$ROOT/apps/sessrumnir/bin/sessrumnir-web.sh"
[ -x "$RAISER" ] || RAISER="$(bash "$ROOT/bin/apps/app-path.sh" sessrumnir 2>/dev/null)/bin/sessrumnir-web.sh"

# Rule 07 — one resolver, one documented default: the shell's own fixed port.
# Read at call time, so a test (and a human) can point the door at another shell.
bridge_url() { printf '%s' "${SESSRUMNIR_BRIDGE:-http://127.0.0.1:${SESSRUMNIR_PORT:-3890}}"; }
TIMEOUT="${SESSRUMNIR_WIRE_TIMEOUT:-20}"
CHARS_DEFAULT="${SESSRUMNIR_WIRE_CHARS:-900}"

EXIT_NO_SHELL=3
EXIT_USAGE=2

. "$ROOT/bin/agents/msg-origin.sh"

# Rule 07 — one documented default: the app's own config folder. Read at call time.
door_path() { printf '%s' "${SESSRUMNIR_DOOR:-${XDG_CONFIG_HOME:-$HOME/.config}/sessrumnir/session-door.sock}"; }
door_open() { [ -S "$(door_path)" ]; }

# _door <verb> [session] [from] [text-or-chars] → the reply rendered; exit 3 when nobody listens.
_door() {
  python3 - "$(door_path)" "$TIMEOUT" "$@" <<'PY'
import json, socket, sys
path, timeout, verb = sys.argv[1], float(sys.argv[2]), sys.argv[3]
rest = sys.argv[4:] + ["", "", ""]
request = {"verb": "sessions" if verb in ("seats", "status") else verb, "session": rest[0]}
if verb == "send":
    request.update({"from": rest[1], "text": rest[2]})
if verb == "read":
    request["chars"] = int(rest[1] or 0)
try:
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(timeout)
        s.connect(path)
        s.sendall((json.dumps(request) + "\n").encode())
        raw = b""
        while not raw.endswith(b"\n"):
            chunk = s.recv(65536)
            if not chunk:
                break
            raw += chunk
    d = json.loads(raw)
except (OSError, ValueError) as error:
    print(f'sessrumnir-wire[1]{{state,door,why}}:\n  "no app","{path}","nothing answered there: {error}"', file=sys.stderr)
    raise SystemExit(3)
q = lambda v: '"' + str(v if v is not None else "").replace('"', "'") + '"'
if not d.get("ok"):
    print(f'sessrumnir-wire[1]{{verb,failed}}:\n  {q(verb)},{q(d.get("error"))}', file=sys.stderr)
    raise SystemExit(1)
if verb == "status":
    print(f'sessrumnir-wire[1]{{state,door,sessions}}:\n  "up",{q(path)},"{len(d["sessions"])}"')
elif verb == "seats":
    print(f'sessrumnir-wire[{len(d["sessions"])}]{{session,id,workspace,busy,active}}:')
    for row in d["sessions"]:
        print("  " + ",".join(q(v) for v in (row.get("name"), row.get("sessionId"), row.get("workspace"),
                                                "yes" if row.get("busy") else "no", "yes" if row.get("active") else "no")))
elif verb == "send":
    print(f'sessrumnir-wire[1]{{session,state,line}}:\n  {q(d.get("session"))},{q(d.get("state"))},{q(d.get("line"))}')
else:
    text = (d.get("answer") or "").strip()
    if not text:
        print('sessrumnir-wire[1]{state,detail}:\n  "no answer","that session has no answer yet"')
    else:
        print(f'sessrumnir-wire[1]{{session,busy,asked}}:\n  {q(d.get("session"))},{q("yes" if d.get("busy") else "no")},{q(d.get("asked"))}')
        print(text)
PY
}

usage() { sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; }

die()  { printf 'error: %s\n' "$*" >&2; exit "$EXIT_USAGE"; }
no_shell() {
  printf 'sessrumnir-wire[1]{state,bridge,why}:\n  "no shell","%s","nothing answered there — a seat only answers while the app is running"\n' "$(bridge_url)" >&2
  printf 'help: %s start   (then: %s seats)\n' "$RAISER" "$0" >&2
  exit "$EXIT_NO_SHELL"
}

# _post <channel> <json-array-of-args> → prints "<http_code>\n<body>".
# A silent shell yields code 000 and an empty body; the CALLER decides that the shell
# is down (a `no_shell` raised inside a command substitution would only leave the
# subshell, and the refusal would be swallowed — the fault this test exists to catch).
_post() {
  local channel="$1" args_json="$2" out code body
  out="$(curl -sS -m "$TIMEOUT" -o /dev/stdout -w '\n%{http_code}' \
      -X POST -H 'Content-Type: application/json' \
      --data "$args_json" "$(bridge_url)/api/$channel" 2>/dev/null)" || out="000"
  [ -n "$out" ] || out="000"
  code="${out##*$'\n'}"
  body="${out%$'\n'*}"
  [ "$out" = "000" ] && code="000" && body=""
  printf '%s\n%s\n' "$code" "$body"
}

_assert_ok() {  # <code> <body> <what>
  local code="$1" body="$2" what="$3"
  case "$code" in
    2*) return 0 ;;
    000|"") no_shell ;;
  esac
  printf 'sessrumnir-wire[1]{verb,failed,detail}:\n  "%s","%s","%s"\n' "$what" "$code" "$(printf '%s' "$body" | head -c 300)" >&2
  exit 1
}

verb_status() {
  if door_open; then _door status; return; fi
  local out code
  out="$(_post 'workspace:get-active' '[]')"
  code="${out%%$'\n'*}"; out="${out#*$'\n'}"
  _assert_ok "$code" "$out" status
  printf 'sessrumnir-wire[2]{state,bridge}:\n  "up","%s"\n' "$(bridge_url)"
  printf '%s' "$out" | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
print("active: %s" % (d.get("name") or d.get("id") or "none"))
'
}

verb_seats() {
  if door_open; then _door seats; return; fi
  local out code
  out="$(_post 'seat:list' '[]')"
  code="${out%%$'\n'*}"; out="${out#*$'\n'}"
  _assert_ok "$code" "$out" seats
  printf '%s' "$out" | python3 -c '
import json,sys
d=json.load(sys.stdin)
seats = d if isinstance(d,list) else (d.get("seats") or [])
if not seats:
    print("sessrumnir-wire[1]{state,detail}:\n  \"no seats\",\"the shell answers but holds no workspace — open one in Sessrúmnir\"")
    raise SystemExit(0)
print("sessrumnir-wire[%d]{seat,path,state,pid,active}:" % len(seats))
for s in seats:
    q=lambda v: chr(34)+str(v if v is not None else "").replace(chr(34),chr(39))+chr(34)
    print("  %s,%s,%s,%s,%s" % (q(s.get("name") or s.get("id")), q(s.get("path")),
          q(s.get("status") or "unknown"), q(s.get("pid") or "-"),
          q("yes" if s.get("active") else "no")))
'
}

verb_send() {
  local seat="${1:-}"; shift || true
  if [ "${1:-}" = --from ]; then local YMIR_MSG_FROM="${2:-}"; shift 2 || die "--from needs a sender"; fi
  local line="${*:-}"
  [ -n "$seat" ] && [ -n "$line" ] || die "send needs a session and one line"
  local from; from="$(msg_origin)"
  if door_open; then _door send "$seat" "$from" "$line"; return; fi
  line="[from $from] $line"
  local out code
  out="$(_post 'seat:prompt' "$(python3 -c 'import json,sys;print(json.dumps([sys.argv[1],sys.argv[2]]))' "$seat" "$line")")"
  code="${out%%$'\n'*}"; out="${out#*$'\n'}"
  _assert_ok "$code" "$out" send
  printf 'sessrumnir-wire[2]{seat,state}:\n  "%s","sent"\n' "$seat"
}

verb_read() {
  local seat="active" chars="$CHARS_DEFAULT"
  while [ $# -gt 0 ]; do
    case "$1" in
      --chars) chars="${2:-$CHARS_DEFAULT}"; shift 2 ;;
      *) seat="${1:-active}"; shift ;;
    esac
  done
  if door_open; then _door read "$seat" "$chars"; return; fi
  local out code
  out="$(_post 'seat:last-answer' "$(python3 -c 'import json,sys;print(json.dumps([sys.argv[1],int(sys.argv[2])]))' "$seat" "$chars")")"
  code="${out%%$'\n'*}"; out="${out#*$'\n'}"
  _assert_ok "$code" "$out" read
  printf '%s' "$out" | python3 -c '
import json,sys
d=json.load(sys.stdin)
text=(d.get("text") or "").strip()
if not text:
    print("sessrumnir-wire[1]{state,detail}:\n  \"no answer\",\"%s\"" % (d.get("detail") or "that seat has no answer recorded yet"))
    raise SystemExit(0)
print("sessrumnir-wire[3]{seat,answered_at,chars}:")
print("  \"%s\",\"%s\",\"%d\"" % (d.get("seat") or "active", d.get("at") or "", len(text)))
print(text)
'
}

# ── the fixture: prove the three verbs without the desktop app ────────────────
self_test() {
  local tmp port log pid rc=0
  tmp="$(mktemp -d)"; log="$tmp/fixture.log"
  port="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')"
  cat > "$tmp/fixture.py" <<'PY'
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

class H(BaseHTTPRequestHandler):
    def log_message(self, *a):  # silence
        pass
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("content-length") or 0))
        try: args = json.loads(body or b"[]")
        except Exception: args = []
        ch = self.path.rsplit("/", 1)[-1]
        seats = [{"id": "ws-1", "name": "sessrumnir-wire-fixture", "path": "/tmp/fixture",
                  "active": True, "status": "running", "pid": 4242}]
        if ch == "workspace:get-active":
            out = {"id": "ws-1", "name": "fixture"}
        elif ch == "seat:list":
            out = seats
        elif ch == "seat:prompt":
            out = {"accepted": True, "seat": args[0] if args else "", "echo": args[1] if len(args) > 1 else ""}
        elif ch == "seat:last-answer":
            out = {"seat": "sessrumnir-wire-fixture", "at": "2026-11-09T03:00:00Z",
                   "text": "the answer a seat gave: " + json.dumps(args)[:120]}
        else:
            self.send_response(404); self.end_headers(); self.wfile.write(b'{"error":"unknown"}'); return
        payload = json.dumps(out).encode()
        self.send_response(200); self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(payload))); self.end_headers(); self.wfile.write(payload)

HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
  python3 "$tmp/fixture.py" "$port" >"$log" 2>&1 &
  pid=$!
  trap 'kill "$pid" 2>/dev/null; rm -rf "$tmp"' RETURN
  local i=0
  while [ "$i" -lt 30 ]; do
    curl -sS -m 1 -o /dev/null "http://127.0.0.1:$port/" 2>/dev/null && break
    i=$((i+1)); sleep 0.1
  done

  SESSRUMNIR_BRIDGE="http://127.0.0.1:$port"
  local SESSRUMNIR_DOOR="$tmp/none.sock"
  local out
  out="$(verb_status 2>&1)" || rc=1
  case "$out" in *'"up"'*) printf '  ok   status answers the bridge\n' ;; *) printf '  not ok status answers the bridge: %s\n' "$out"; rc=1 ;; esac
  out="$(verb_seats 2>&1)" || rc=1
  case "$out" in *sessrumnir-wire-fixture*) printf '  ok   seats lists the workspace, its state and its pid\n' ;; *) printf '  not ok seats lists a seat: %s\n' "$out"; rc=1 ;; esac
  out="$(verb_send "sessrumnir-wire-fixture" "hello seat" 2>&1)" || rc=1
  case "$out" in *'"sent"'*) printf '  ok   send hands one line to a seat\n' ;; *) printf '  not ok send hands one line: %s\n' "$out"; rc=1 ;; esac
  out="$(verb_read "sessrumnir-wire-fixture" 2>&1)" || rc=1
  case "$out" in *"the answer a seat gave"*) printf '  ok   read returns the last answer\n' ;; *) printf '  not ok read returns the last answer: %s\n' "$out"; rc=1 ;; esac

  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  out="$(SESSRUMNIR_BRIDGE="http://127.0.0.1:$port" verb_seats 2>&1)"; local code=$?
  [ "$code" -eq "$EXIT_NO_SHELL" ] && printf '  ok   a silent shell is refused (exit %s), never faked as "sent"\n' "$EXIT_NO_SHELL" \
    || { printf '  not ok a silent shell is refused (got exit %s)\n' "$code"; rc=1; }
  case "$out" in *"nothing answered"*) printf '  ok   the refusal says the shell is not answering, and names the door\n' ;; *) printf '  not ok the refusal says why\n'; rc=1 ;; esac

  # the running app's socket: a stand-in that echoes what it was asked
  cat > "$tmp/door.py" <<'PY'
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen()
while True:
    c, _ = s.accept()
    d = json.loads(c.makefile().readline())
    if d["verb"] == "send":
        out = {"ok": True, "session": d["session"], "state": "read back", "line": "[from %s] %s" % (d["from"], d["text"])}
    elif d["verb"] == "read":
        out = {"ok": True, "session": d["session"], "busy": False, "asked": "q", "answer": "the app's answer"}
    else:
        out = {"ok": True, "sessions": [{"name": "ledger", "sessionId": "s1", "workspace": "proj", "active": True}]}
    c.sendall((json.dumps(out) + "\n").encode()); c.close()
PY
  SESSRUMNIR_DOOR="$tmp/app.sock"
  python3 "$tmp/door.py" "$SESSRUMNIR_DOOR" & local dpid=$!
  i=0; while [ "$i" -lt 30 ] && ! door_open; do i=$((i+1)); sleep 0.1; done
  out="$(verb_seats 2>&1)"; case "$out" in *'"ledger"'*) printf '  ok   the app door lists its sessions\n' ;; *) printf '  not ok app door sessions: %s\n' "$out"; rc=1 ;; esac
  out="$(verb_send ledger --from 'agent tester' 'hello session' 2>&1)"
  case "$out" in *'"read back"'*'[from agent tester'*'] hello session'*) printf '  ok   a sent line is stamped with its sender and read back\n' ;; *) printf '  not ok app door send: %s\n' "$out"; rc=1 ;; esac
  out="$(verb_read ledger 2>&1)"; case "$out" in *"the app's answer"*) printf '  ok   read returns the session answer\n' ;; *) printf '  not ok app door read: %s\n' "$out"; rc=1 ;; esac
  kill "$dpid" 2>/dev/null; wait "$dpid" 2>/dev/null
  out="$(verb_send ledger 'into a dead socket' 2>&1)"; code=$?
  [ "$code" -eq "$EXIT_NO_SHELL" ] && printf '  ok   a dead socket is refused, never faked as sent\n' || { printf '  not ok dead socket (exit %s): %s\n' "$code" "$out"; rc=1; }

  [ "$rc" -eq 0 ] && printf 'sessrumnir-wire self-test: all passed\n' || printf 'sessrumnir-wire self-test: FAILED\n'
  return "$rc"
}

case "${1:-}" in
  ""|-h|--help) usage ;;
  -v|--version) printf '%s\n' "$VERSION" ;;
  --self-test|self-test) self_test ;;
  status) shift; verb_status ;;
  seats) shift; verb_seats ;;
  send) shift; verb_send "$@" ;;
  read) shift; verb_read "$@" ;;
  raiser|door) printf '%s\n' "$RAISER" ;;
  *) printf 'error: unknown verb %s\nhelp: seats | send | read | status | --self-test\n' "$1" >&2; exit "$EXIT_USAGE" ;;
esac
