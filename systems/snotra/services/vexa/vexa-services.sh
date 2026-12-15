#!/usr/bin/env bash
# vexa-services.sh — the small services beside a local Vexa, as labelled systemd user units.
#
#   vexa-services.sh install <vexa-checkout> --owner <name> --email <Vexa sign-in address>
#                            --model <opencode-go model> [--door-allow <tailnet machine or address>]
#                            [--public-url https://<the name the gate serves>] [--online]
#
# install does, and can be run again:
#   ymir-vexa-go-proxy    the model door for the OpenCode Go plan (go-proxy.py)
#   ymir-vexa-calendar    a timer: the house calendar's meetings into Vexa, auto-join off
#   ymir-vexa-door        only with --door-allow: the dashboard on this machine's TAILNET address,
#                         for that one machine (the gate in front). The password-less "test" email
#                         sign-in is refused there.
#   --public-url          Vexa's sign-in callback moves to that address, but only once your own
#                         issuer accepts it (it is asked first); until then nothing changes
#   Vexa's platform model setting -> "custom endpoint" = the model door
# ONLINE: this sends Vexa's chat and meeting model to the OpenCode Go plan. A Vexa whose .env points
# at a local model (vexa-local.sh --route local: confidential meetings) is refused without --online.
# Ports: Vexa's own are read from its .env. The model door's is VEXA_GO_PROXY_PORT, else the one this
# install already has, else the default below. The Go key is the vault's OPENCODE_GO_API_KEY.
# The home (hoard-lib.sh) and the code tree are written into the units: run this from the pin.
# Seams for tests: YMIR_CATALOG_BIN, YMIR_VAULT_DOOR.
# Secrets stay in files of mode 600 under ~/.config/ymir/vexa; none is printed or put on a command line.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
. "$ROOT/bin/gates/loud-stop.sh" vexa-services
. "$ROOT/bin/vault/hoard-lib.sh"
. "$ROOT/systems/snotra/services/vexa/vexa-lib.sh"
HERE="$ROOT/systems/snotra/services/vexa"
usage() { awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}"; }
case "${1-}" in -h|--help) usage; exit 0 ;; install) ;; *) usage >&2; exit 2 ;; esac
DIR="${2-}"; shift; shift || true
OWNER=""; EMAIL=""; MODEL=""; ALLOW=""; PUBLIC=""; ONLINE=0
while [ $# -gt 0 ]; do case "$1" in
  --owner) OWNER="${2-}"; shift 2 ;;
  --email) EMAIL="${2-}"; shift 2 ;;
  --model) MODEL="${2-}"; shift 2 ;;
  --door-allow) ALLOW="${2-}"; shift 2 ;;
  --online) ONLINE=1; shift ;;
  --public-url) PUBLIC="${2-}"; PUBLIC="${PUBLIC%/}"; shift 2 ;;
  *) echo "vexa-services: unknown argument $1" >&2; exit 2 ;;
esac; done
ENVF="$DIR/deploy/compose/.env"
[ -f "$ENVF" ] || { echo "vexa-services: $DIR is not an installed Vexa checkout" >&2; exit 1; }
for pair in "--owner:$OWNER" "--email:$EMAIL" "--model:$MODEL"; do
  [ -n "${pair#*:}" ] || { echo "vexa-services: ${pair%%:*} is required" >&2; exit 2; }
done
case "$OWNER$MODEL$ALLOW$PUBLIC" in *[!A-Za-z0-9._:/-]*) echo "vexa-services: a value has a character that is not allowed" >&2; exit 2 ;; esac
bash "${YMIR_CATALOG_BIN:-$ROOT/bin/model/catalog.sh}" --has "opencode-go/$MODEL" >/dev/null 2>&1 || {
  echo "vexa-services: opencode-go/$MODEL is not listed by bin/model/catalog.sh" >&2; exit 2; }

# Everything is resolved, or refused, before anything is written.
CHAT_URL="$(vexa_env ANTHROPIC_BASE_URL "$ENVF")"
if [ "$ONLINE" = 0 ] && [ -n "$CHAT_URL" ] && [ "${CHAT_URL%/}" != "$VEXA_GO_URL" ]; then
  echo "vexa-services: this Vexa answers on a local model (vexa-local.sh, perhaps --route local for confidential meetings). This install sends chat and meetings to the online Go plan: give --online if you mean that." >&2
  exit 1
fi
API_PORT="$(vexa_port API_GATEWAY_HOST_PORT "$ENVF")"
ADMIN_PORT="$(vexa_port ADMIN_API_PORT "$ENVF")"
UI_PORT=""; [ -z "$ALLOW" ] || UI_PORT="$(vexa_port TERMINAL_PORT "$ENVF")"
ymir_home_root HOMEDIR; hoard_state_dir STATEDIR
[ -d "$HOMEDIR" ] || { echo "vexa-services: there is no home at $HOMEDIR (set YMIR_HOME)" >&2; exit 1; }
CALENDAR_DOOR="$ROOT/systems/snotra/services/calendar/calendar-ask.sh"
VAULT_DOOR="${YMIR_VAULT_DOOR:-$ROOT/bin/vault/hodd.sh}"
for f in "$CALENDAR_DOOR" "$VAULT_DOOR"; do
  [ -f "$f" ] || { echo "vexa-services: $f is missing" >&2; exit 1; }
done
[ -n "$(YMIR_HOME="$HOMEDIR" bash "$VAULT_DOOR" get secrets/platform.env OPENCODE_GO_API_KEY 2>/dev/null || true)" ] || {
  echo "vexa-services: no OPENCODE_GO_API_KEY in the vault (secrets/platform.env)" >&2; exit 1; }

PROJECT="$(vexa_env COMPOSE_PROJECT_NAME "$ENVF")"; PROJECT="${PROJECT:-vexa-v012}"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}/ymir/vexa"
# the model door's port: the environment, else what this install already has, else the one default
PROXY_PORT="${VEXA_GO_PROXY_PORT:-}"
if [ -z "$PROXY_PORT" ] && [ -f "$CFG/services.env" ]; then PROXY_PORT="$(vexa_env VEXA_GO_PROXY_PORT "$CFG/services.env")"; fi
PROXY_PORT="${PROXY_PORT:-27854}"
case "$PROXY_PORT" in *[!0-9]*) echo "vexa-services: VEXA_GO_PROXY_PORT is not a number" >&2; exit 2 ;; esac
API_URL="http://127.0.0.1:$API_PORT"
MIRROR_STATE="$STATEDIR/vexa/calendar-mirror.json"
LIB="${XDG_DATA_HOME:-$HOME/.local/share}/ymir/vexa"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
umask 077
mkdir -p "$CFG" "$LIB" "$UNITS"
install -m 700 "$HERE/go-proxy.py" "$HERE/calendar-mirror.py" "$LIB/"
[ -s "$CFG/proxy.token" ] || python3 -I -c 'import secrets; print(secrets.token_hex(32))' > "$CFG/proxy.token"
# read by vexa-health.sh, which sources it: every value is quoted for the shell
for kv in "VEXA_ENV_FILE=$ENVF" "VEXA_GO_MODEL=$MODEL" "VEXA_NETWORK=${PROJECT}_vexa" "VEXA_PROJECT=$PROJECT" \
  "VEXA_GO_PROXY_PORT=$PROXY_PORT" "VEXA_API_URL=$API_URL" "VEXA_MIRROR_STATE=$MIRROR_STATE" \
  "VEXA_CALENDAR_DOOR=$CALENDAR_DOOR" "YMIR_HOME=$HOMEDIR"; do
  printf '%s=%q\n' "${kv%%=*}" "${kv#*=}"
done > "$CFG/services.env"

LABEL="Ymir · vexa (ymir.service=vexa, ymir.owner=$OWNER)"
cat > "$UNITS/ymir-vexa-go-proxy.service" <<EOF
[Unit]
Description=$LABEL — the model door to the OpenCode Go plan
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
Environment=VEXA_GO_PROXY_TOKEN_FILE=$CFG/proxy.token
Environment=VEXA_GO_PROXY_NETWORK=${PROJECT}_vexa
Environment=VEXA_GO_MODEL=$MODEL
Environment=VEXA_GO_PROXY_PORT=$PROXY_PORT
Environment=OPENCODE_GO_ANTHROPIC_URL=$VEXA_GO_URL
Environment="YMIR_VAULT_DOOR=$VAULT_DOOR"
Environment="YMIR_HOME=$HOMEDIR"
ExecStart=/usr/bin/env python3 $LIB/go-proxy.py
Restart=on-failure
RestartSec=15

[Install]
WantedBy=default.target
EOF
cat > "$UNITS/ymir-vexa-calendar.service" <<EOF
[Unit]
Description=$LABEL — the house calendar's meetings into Vexa

[Service]
Type=oneshot
Environment=VEXA_API_KEY_FILE=$CFG/api.key
Environment=VEXA_API_URL=$API_URL
Environment="VEXA_MIRROR_STATE=$MIRROR_STATE"
Environment="VEXA_CALENDAR_DOOR=$CALENDAR_DOOR"
Environment="YMIR_HOME=$HOMEDIR"
ExecStart=/usr/bin/env python3 $LIB/calendar-mirror.py
EOF
cat > "$UNITS/ymir-vexa-calendar.timer" <<EOF
[Unit]
Description=$LABEL — calendar mirror, every ten minutes

[Timer]
OnBootSec=3min
OnUnitActiveSec=10min

[Install]
WantedBy=timers.target
EOF

if [ -n "$ALLOW" ]; then
  SELF="$(tailscale ip -4 | head -1)"
  case "$ALLOW" in 100.*) PEER="$ALLOW" ;; *) PEER="$(tailscale ip -4 "$ALLOW" | head -1)" ;; esac
  [ -n "$SELF" ] && [ -n "$PEER" ] || { echo "vexa-services: no tailnet address for this machine or $ALLOW" >&2; exit 1; }
  cat > "$CFG/Caddyfile" <<EOF
{
	admin off
	auto_https off
}
:$UI_PORT {
	bind $SELF
	@stranger not remote_ip $PEER $SELF
	respond @stranger 403
	@debuglogin path /api/auth/login /api/auth/login/*
	respond @debuglogin 403
	reverse_proxy 127.0.0.1:$UI_PORT
}
EOF
  chmod 644 "$CFG/Caddyfile"
  cat > "$UNITS/ymir-vexa-door.service" <<EOF
[Unit]
Description=$LABEL — the dashboard on the tailnet, for the gate only
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
ExecStartPre=-/usr/bin/docker rm -f ymir-vexa-door
ExecStart=/usr/bin/docker run --rm --name ymir-vexa-door --network host --cap-drop ALL --cap-add NET_BIND_SERVICE --label ymir.owner=$OWNER --label ymir.service=vexa -v $CFG/Caddyfile:/etc/caddy/Caddyfile:ro caddy:2
ExecStop=/usr/bin/docker stop ymir-vexa-door
Restart=on-failure
RestartSec=15

[Install]
WantedBy=default.target
EOF
fi

# Vexa's side: the person's key for the mirror, and "custom endpoint" = the model door.
ENVF="$ENVF" CFG="$CFG" EMAIL="$EMAIL" MODEL="$MODEL" NETWORK="${PROJECT}_vexa" \
ADMIN_PORT="$ADMIN_PORT" PROXY_PORT="$PROXY_PORT" python3 -I - <<'PY'
import json, os, subprocess, urllib.error, urllib.parse, urllib.request
e = os.environ
env = dict(l.rstrip("\n").split("=", 1) for l in open(e["ENVF"]) if "=" in l and not l.startswith("#"))
admin = "http://127.0.0.1:" + e["ADMIN_PORT"]
def call(method, url, headers, body=None):
    req = urllib.request.Request(url, None if body is None else json.dumps(body).encode(),
                                 {"content-type": "application/json", **headers}, method=method)
    with urllib.request.urlopen(req, timeout=30) as reply:
        return json.load(reply)
keyfile = e["CFG"] + "/api.key"
if not (os.path.exists(keyfile) and os.path.getsize(keyfile)):
    head = {"X-Admin-API-Key": env["ADMIN_TOKEN"]}
    user = call("GET", f"{admin}/admin/users/email/{urllib.parse.quote(e['EMAIL'].lower())}", head)
    token = call("POST", f"{admin}/admin/users/{user['id']}/tokens?scopes=bot,tx,browser&name=calendar-mirror", head)
    with open(keyfile, "w") as fh:
        fh.write(token["token"] + "\n")
gateway = subprocess.run(["docker", "network", "inspect", e["NETWORK"], "--format",
                          "{{(index .IPAM.Config 0).Gateway}}"], capture_output=True, text=True, check=True).stdout.strip()
with open(e["CFG"] + "/proxy.token") as fh:
    token = fh.read().strip()
call("PUT", f"{admin}/internal/settings/models", {"X-Internal-Secret": env["INTERNAL_API_SECRET"]},
     {"mode": "custom", "base_url": f"http://{gateway}:{e['PROXY_PORT']}", "api_key": token,
      "model": e["MODEL"], "meeting_model": e["MODEL"]})
print("vexa-services: Vexa's custom endpoint is the model door, model " + e["MODEL"])
PY

systemctl --user daemon-reload
systemctl --user enable -q ymir-vexa-go-proxy.service ymir-vexa-calendar.timer
systemctl --user restart ymir-vexa-go-proxy.service ymir-vexa-calendar.timer
systemctl --user start ymir-vexa-calendar.service || echo "vexa-services: the first calendar mirror failed; see journalctl --user -u ymir-vexa-calendar" >&2
if [ -n "$ALLOW" ]; then
  systemctl --user enable -q ymir-vexa-door.service
  systemctl --user restart ymir-vexa-door.service
fi
if [ -n "$PUBLIC" ]; then
  ISSUER="$(sed -n 's/^OIDC_ISSUER=//p' "$ENVF" | head -1)"; CLIENT="$(sed -n 's/^OIDC_CLIENT_ID=//p' "$ENVF" | head -1)"
  [ -n "$ISSUER" ] && [ -n "$CLIENT" ] || { echo "vexa-services: this Vexa has no own sign-in (OIDC) to move" >&2; exit 1; }
  # Dex checks the callback at a connector's door (400 when it is not registered for the client)
  code="$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -G "${ISSUER%/}/auth/google" --data-urlencode "client_id=$CLIENT" \
    --data-urlencode "redirect_uri=$PUBLIC/api/auth/callback/oidc" -d response_type=code -d scope=openid -d state=probe || true)"
  case "$code" in
    30?) if grep -qx "NEXTAUTH_URL=$PUBLIC" "$ENVF"; then echo "vexa-services: sign-in already returns to $PUBLIC"
         else
           [ -f "$ENVF.before-public-url" ] || cp -p "$ENVF" "$ENVF.before-public-url"
           if grep -q '^NEXTAUTH_URL=' "$ENVF"; then sed -i "s|^NEXTAUTH_URL=.*|NEXTAUTH_URL=$PUBLIC|" "$ENVF"
           else printf 'NEXTAUTH_URL=%s\n' "$PUBLIC" >> "$ENVF"; fi
           (cd "$DIR/deploy/compose" && docker compose -p "$PROJECT" -f docker-compose.yml -f docker-compose.ymir.yml up -d --no-deps terminal)
           echo "vexa-services: sign-in now returns to $PUBLIC"
         fi ;;
    *) echo "vexa-services: the issuer does not accept $PUBLIC/api/auth/callback/oidc yet (HTTP ${code:-none}); sign-in left as it was" >&2; exit 3 ;;
  esac
fi
echo "vexa-services: installed. Prove it with vexa-health.sh"
