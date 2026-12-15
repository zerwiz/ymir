#!/usr/bin/env bash
# vexa-services.sh install, proven on a throwaway checkout: no Docker, tailscale, systemd, vault or
# network. Those are stand-ins; Vexa's admin API is a small server on this machine.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SUT="$ROOT/systems/snotra/services/vexa/vexa-services.sh"
MIRROR="$ROOT/systems/snotra/services/vexa/calendar-mirror.py"
PROXY="$ROOT/systems/snotra/services/vexa/go-proxy.py"
T="$(mktemp -d)"; API_PID=""; trap '[ -z "$API_PID" ] || kill "$API_PID" 2>/dev/null; rm -rf "$T"' EXIT
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }

mkdir -p "$T/bin" "$T/user" "$T/the home"
cat > "$T/bin/tailscale" <<'STUB'
#!/bin/sh
case "$3" in "") echo 198.51.100.1 ;; gatebox) echo 198.51.100.2 ;; esac
STUB
printf '#!/bin/sh\n[ "$1 $2" = "network inspect" ] && echo 192.0.2.1\nexit 0\n' > "$T/bin/docker"
printf '#!/bin/sh\necho "$*" >> "%s/systemctl.log"\n' "$T" > "$T/bin/systemctl"
printf '#!/bin/sh\n[ "$1 $2" = "--has opencode-go/o1" ]\n' > "$T/bin/catalog"
printf '[ "$*" = "names secrets/platform.env" ] && echo OPENCODE_GO_API_KEY\n[ "$1 $2 $3 $4" = "get secrets/platform.env OPENCODE_GO_API_KEY --out" ] && echo go-key-stand-in > "$5"\nexit 0\n' > "$T/bin/vault"
printf 'exit 1\n' > "$T/bin/vault-empty"
chmod +x "$T/bin/"*

cat > "$T/api.py" <<'PY'
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

class Api(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def answer(self):
        body = self.rfile.read(int(self.headers.get("content-length") or 0)).decode()
        with open(sys.argv[2], "a") as fh:
            fh.write(f"{self.command} {self.path} {body}\n")
        data = json.dumps({"id": 1, "token": "vexa-user-key"}).encode()
        self.send_response(200)
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PUT = answer

server = HTTPServer(("127.0.0.1", 0), Api)
with open(sys.argv[1], "w") as fh:
    fh.write(str(server.server_port))
server.serve_forever()
PY
python3 -I "$T/api.py" "$T/api.port" "$T/api.log" & API_PID=$!
for _ in $(seq 100); do [ -s "$T/api.port" ] && break; python3 -I -c 'import time; time.sleep(0.05)'; done
ADMIN="$(cat "$T/api.port")"

export PATH="$T/bin:$PATH" HOME="$T/user" XDG_CONFIG_HOME="$T/user/cfg" XDG_DATA_HOME="$T/user/data" \
  YMIR_HOME="$T/the home" YMIR_LOUD_STOP_NOTIFY=0 YMIR_CATALOG_BIN="$T/bin/catalog" YMIR_VAULT_DOOR="$T/bin/vault" \
  no_proxy=127.0.0.1
unset YMIR_HOARD YMIR_STATE_DIR YMIR_CONFIG_DIR VEXA_GO_PROXY_PORT OPENCODE_GO_ANTHROPIC_URL VEXA_API_URL
GW=192.0.2.1  # a documentation address: the stand-in gateway
CFG="$XDG_CONFIG_HOME/ymir/vexa"; UNITS="$XDG_CONFIG_HOME/systemd/user"; ENVF="$T/vexa/deploy/compose/.env"

fresh() {  # <ANTHROPIC_BASE_URL> — a new fake install and a machine with nothing installed
  rm -rf "$T/vexa" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"; : > "$T/api.log"
  mkdir -p "$T/vexa/deploy/compose"
  printf 'COMPOSE_PROJECT_NAME=demo\nAPI_GATEWAY_HOST_PORT=21111  # gateway\nADMIN_API_PORT=%s\nTERMINAL_PORT=23333\nADMIN_TOKEN=a\nINTERNAL_API_SECRET=s\nANTHROPIC_BASE_URL=%s\n' \
    "$ADMIN" "$1" > "$ENVF"
}
install_() { bash "$SUT" install "$T/vexa" --owner seat1 --email a@example.com --model o1 "$@" 2>&1; }
untouched() { [ ! -e "$CFG/services.env" ] && [ ! -e "$UNITS/ymir-vexa-go-proxy.service" ] && [ ! -s "$T/api.log" ]; }
unit_env() { sed -n 's/^Environment="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$UNITS/$1"; }
has() { grep -qxF -- "$2" <(unit_env "$1"); }

# --- ports, home and code tree ----------------------------------------------
fresh ""; out="$(install_ --door-allow gatebox)"; rc=$?
ok "install exits 0" '[ "$rc" = 0 ] || { echo "$out"; false; }'
ok "no key is printed" '! grep -Eq "go-key-stand-in|vexa-user-key" <<<"$out"'
PORT="$(unit_env ymir-vexa-go-proxy.service | sed -n 's/^VEXA_GO_PROXY_PORT=//p')"
ok "the door's port is five digits" '[[ "$PORT" =~ ^[1-9][0-9]{4}$ ]]'
ok "Vexa is given the same port" 'grep -qF "\"base_url\": \"http://${GW}:$PORT\"" "$T/api.log"'
ok "the health check is given the same port" 'grep -qx "VEXA_GO_PROXY_PORT=$PORT" "$CFG/services.env"'
ok "the door gets the Go address and the vault door, never the key" \
  'has ymir-vexa-go-proxy.service OPENCODE_GO_ANTHROPIC_URL=https://opencode.ai/inference/go/anthropic &&
   has ymir-vexa-go-proxy.service "YMIR_VAULT_DOOR=$T/bin/vault" && ! grep -rq go-key-stand-in "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"'
ok "the gateway port is read from Vexa's .env" 'has ymir-vexa-calendar.service VEXA_API_URL=http://127.0.0.1:21111'
ok "the calendar door is this tree's" \
  'has ymir-vexa-calendar.service "VEXA_CALENDAR_DOOR=$ROOT/systems/snotra/services/calendar/calendar-ask.sh"'
ok "the mirror's state is in the resolved home" \
  'has ymir-vexa-calendar.service "VEXA_MIRROR_STATE=$T/the home/state/vexa/calendar-mirror.json" &&
   has ymir-vexa-calendar.service "YMIR_HOME=$T/the home"'
ok "a home with a space in its path reads back for the health check" \
  '[ "$(. "$CFG/services.env"; printf %s "$YMIR_HOME")" = "$T/the home" ]'

# --- the tailnet door -------------------------------------------------------
F="$CFG/Caddyfile"
ok "the door listens on the terminal port, on the tailnet address only" \
  'grep -qx ":23333 {" "$F" && grep -qx "	bind 198.51.100.1" "$F" && grep -qx "	reverse_proxy 127.0.0.1:23333" "$F"'
ok "only the named machine and this one get in" \
  'grep -qx "	@stranger not remote_ip 198.51.100.2 198.51.100.1" "$F" && grep -qx "	respond @stranger 403" "$F"'
ok "the password-less sign-in is refused there" \
  'grep -qx "	@debuglogin path /api/auth/login /api/auth/login/\*" "$F" && grep -qx "	respond @debuglogin 403" "$F"'
ok "the door's unit is enabled" 'grep -q "enable -q ymir-vexa-door.service" "$T/systemctl.log"'
fresh ""; install_ >/dev/null
ok "without --door-allow there is no door" '[ ! -e "$CFG/Caddyfile" ] && [ ! -e "$UNITS/ymir-vexa-door.service" ]'
fresh ""; ok "a machine tailscale does not know is a refusal" '! install_ --door-allow nobody >/dev/null'

fresh ""; VEXA_GO_PROXY_PORT=24444 install_ >/dev/null; install_ >/dev/null
ok "a chosen port is kept by the next install" 'has ymir-vexa-go-proxy.service VEXA_GO_PROXY_PORT=24444'

# --- confidential meetings --------------------------------------------------
fresh "http://${GW}:9999"; out="$(install_)"; rc=$?
ok "a local-model Vexa is refused, naming the flag, with nothing written" \
  '[ "$rc" != 0 ] && grep -q -- "--online" <<<"$out" && untouched'
ok "--online says yes to the online plan" 'install_ --online >/dev/null'
fresh https://opencode.ai/inference/go/anthropic
ok "a Vexa already on the Go plan needs no flag" 'install_ >/dev/null'

# --- refused when missing ---------------------------------------------------
for key in API_GATEWAY_HOST_PORT ADMIN_API_PORT TERMINAL_PORT; do
  fresh ""; sed -i.bak "/^$key=/d" "$ENVF"; out="$(install_ --door-allow gatebox)"; rc=$?
  ok "no $key in Vexa's .env is a refusal that names it" '[ "$rc" != 0 ] && grep -q "$key" <<<"$out" && untouched'
done
fresh ""; out="$(YMIR_VAULT_DOOR="$T/bin/vault-empty" install_)"; rc=$?
ok "no Go key in the vault is a refusal" '[ "$rc" != 0 ] && grep -q OPENCODE_GO_API_KEY <<<"$out" && untouched'
fresh ""; out="$(YMIR_HOME="$T/nowhere" install_)"; rc=$?
ok "no home is a refusal" '[ "$rc" != 0 ] && untouched'

printf 'k\n' > "$T/key"
for name in VEXA_API_URL VEXA_MIRROR_STATE VEXA_CALENDAR_DOOR; do
  out="$(env VEXA_API_URL=http://127.0.0.1:9 VEXA_MIRROR_STATE="$T/s.json" VEXA_CALENDAR_DOOR="$T/door" \
    VEXA_API_KEY_FILE="$T/key" "$name=" python3 -I "$MIRROR" 2>&1)"; rc=$?
  ok "the mirror refuses without $name" '[ "$rc" != 0 ] && grep -q "$name is not set" <<<"$out"'
done
out="$(VEXA_GO_PROXY_TOKEN_FILE="$T/key" python3 -I "$PROXY" 2>&1)"; rc=$?
ok "the model door refuses without its port and address" \
  '[ "$rc" != 0 ] && grep -q "VEXA_GO_PROXY_PORT, OPENCODE_GO_ANTHROPIC_URL" <<<"$out"'

[ "$fails" = 0 ]
