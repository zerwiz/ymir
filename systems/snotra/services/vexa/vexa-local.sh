#!/usr/bin/env bash
# vexa-local.sh — wire a local Vexa v0.12 compose install to the house's own transcription and model door.
#
#   vexa-local.sh render <vexa-checkout> --model <local-id> --owner <name> [--online <opencode-go model>]
#                        [--route auto|local] [--stt-model small]
#                        [--sign-in <https issuer> [--sign-in-name <label>] [--sign-in-connector <id>]]
#   vexa-local.sh up    <vexa-checkout>                 build the labelled images and raise the stack
#
# render writes only inside <vexa-checkout>/deploy/compose (which Vexa's own installer made):
#   docker-compose.ymir.yml        ymir.owner / ymir.service labels on every service, and the
#                                  transcription unit (no host port; reached on the stack's network)
#   Dockerfile.transcription-ymir  upstream's CPU Dockerfile without the BuildKit-only cache mount
#   .env                           transcription, images and model door (backup: .env.before-ymir)
# Online first (the model law): with --online, render probes that route with the house's
# OPENCODE_GO_API_KEY and uses it; the local rail is taken only when the probe fails, and render
# says so. This is decided at render time, not per turn: run render and up again to switch back.
# --route local keeps every turn on this machine (confidential meetings).
# The owner is --owner or YMIR_SEAT, with no default. A model id must be listed: --model as
# llama-swap/<id> in bin/model/catalog.sh or by the rail resolver, --online as opencode-go/<id>.
# The rail's port and key NAME come from bin/model/rail-resolve.sh (VEXA_LOCAL_MODEL_PORT and
# VEXA_LOCAL_KEY_NAME override). The key goes into .env (mode 600) only and is never printed.
# --sign-in adds your own OpenID Connect issuer to Vexa's web page (patches/terminal-oidc.patch,
# client id "vexa", secret in the vault as VEXA_OIDC_CLIENT_SECRET). Register the return address
# <page>/api/auth/callback/oidc at the issuer. A later render keeps it.
# --sign-in-connector names the issuer's one connector to use: the page then goes straight to it,
# with no chooser and no click (a connector that sits behind your own sign-in gate, for example).
# Online base: OPENCODE_GO_ANTHROPIC_URL, default the provider's Anthropic-compatible Go endpoint.
# Seams for tests: VEXA_LOCAL_MODEL_KEY, VEXA_LOCAL_ONLINE_KEY, VEXA_LOCAL_ONLINE_PROBE,
# VEXA_LOCAL_GATEWAY, YMIR_CATALOG_BIN, YMIR_RAIL_RESOLVE_BIN.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
set -euo pipefail
. "$ROOT/bin/gates/loud-stop.sh" vexa-local
usage() { awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}"; }
case "${1-}" in -h|--help) usage; exit 0 ;; render|up) ;; *) usage >&2; exit 2 ;; esac

VERB="$1"; DIR="${2-}"; shift; shift || true
MODEL=""; ONLINE=""; ROUTE="auto"; OWNER="${YMIR_SEAT:-}"; STT="small"; SIGNIN=""; SIGNIN_NAME=""; SIGNIN_VIA=""
while [ $# -gt 0 ]; do case "$1" in
  --model) MODEL="${2-}"; shift 2 ;;
  --online) ONLINE="${2-}"; shift 2 ;;
  --route) ROUTE="${2-}"; shift 2 ;;
  --owner) OWNER="${2-}"; shift 2 ;;
  --stt-model) STT="${2-}"; shift 2 ;;
  --sign-in) SIGNIN="${2-}"; shift 2 ;;
  --sign-in-name) SIGNIN_NAME="${2-}"; shift 2 ;;
  --sign-in-connector) SIGNIN_VIA="${2-}"; shift 2 ;;
  *) echo "vexa-local: unknown argument $1" >&2; exit 2 ;;
esac; done
C="$DIR/deploy/compose"
[ -f "$C/docker-compose.yml" ] && [ -f "$C/.env" ] || {
  echo "vexa-local: $DIR is not an installed Vexa checkout (deploy/compose/.env missing). Run Vexa's installer first." >&2; exit 1; }
PROJECT="$(sed -n 's/^COMPOSE_PROJECT_NAME=//p' "$C/.env" | head -1)"; PROJECT="${PROJECT:-vexa-v012}"
TAG="$(sed -n 's/^IMAGE_TAG=//p' "$C/.env" | head -1)"; TAG="${TAG:-v012}"

if [ "$VERB" = up ]; then
  [ -f "$C/docker-compose.ymir.yml" ] || { echo "vexa-local: render first" >&2; exit 1; }
  WHO="$(sed -n 's/^      ymir\.owner: //p' "$C/docker-compose.ymir.yml" | head -1)"
  # containers the runtime spawns inherit their image's labels
  printf 'FROM vexaai/vexa-bot:%s\nLABEL ymir.owner="%s" ymir.service=vexa\n' "$TAG" "$WHO" \
    | docker build -q -t "vexaai/vexa-bot:$TAG-ymir" - >/dev/null
  # the worker also gets a claude wrapper: the online provider wants one stable session id per
  # conversation, and Vexa's runtime forwards no custom-header setting of its own
  W="$C/worker-ymir"; mkdir -p "$W"
  printf '%s\n' '#!/bin/sh' \
    'export ANTHROPIC_CUSTOM_HEADERS="x-opencode-session: vexa-${VEXA_UNIT_ID:-worker}-${VEXA_CHAT_SESSION:-main}"' \
    'exec /usr/bin/claude "$@"' > "$W/claude"
  printf 'FROM vexaai/v012-agent-worker:%s\nLABEL ymir.owner="%s" ymir.service=vexa\nCOPY claude /usr/local/bin/claude\nRUN chmod 755 /usr/local/bin/claude\n' \
    "$TAG" "$WHO" > "$W/Dockerfile"
  docker build -q -t "vexaai/v012-agent-worker:$TAG-ymir" "$W" >/dev/null
  docker build -q -f "$C/Dockerfile.transcription-ymir" --label "ymir.owner=$WHO" --label ymir.service=vexa \
    -t "vexaai/v012-transcription-cpu:$TAG-ymir" "$DIR" >/dev/null
  if grep -q '^OIDC_ISSUER=.' "$C/.env"; then   # the web page with the house's own sign-in
    P="$ROOT/systems/snotra/services/vexa/patches/terminal-oidc.patch"
    if ! git -C "$DIR" apply --reverse --check "$P" 2>/dev/null; then
      # an earlier version of this patch may be in place: those files are the patch's own, so start them clean
      git -C "$DIR" apply --numstat "$P" | cut -f3 | while IFS= read -r f; do git -C "$DIR" checkout -q -- "$f"; done
      git -C "$DIR" apply "$P"
    fi
    docker build -q --label "ymir.owner=$WHO" --label ymir.service=vexa \
      -t "vexaai/v012-terminal:$TAG-ymir" "$DIR/clients/terminal" >/dev/null
  fi
  cd "$C" && exec docker compose -p "$PROJECT" -f docker-compose.yml -f docker-compose.ymir.yml up -d
fi

[ -n "$MODEL" ] || { echo "vexa-local: --model <id> is required (bin/model/catalog.sh lists what is served)" >&2; exit 2; }
[ -n "$OWNER" ] || { echo "vexa-local: no owner. Give --owner <name> or set YMIR_SEAT." >&2; exit 2; }
# every value below ends up in .env, YAML or JSON: one plain charset each
allow() { case "$2" in *[!$3]*) echo "vexa-local: $1 has a character that is not allowed" >&2; exit 2 ;; esac; }
allow --owner "$OWNER" 'A-Za-z0-9._-'
allow --model "$MODEL" 'A-Za-z0-9._:@/-'
allow --online "$ONLINE" 'A-Za-z0-9._:@/-'
allow --stt-model "$STT" 'A-Za-z0-9._/-'
catalog() { bash "${YMIR_CATALOG_BIN:-$ROOT/bin/model/catalog.sh}" --has "$1" >/dev/null 2>&1; }
RAIL="$(bash "${YMIR_RAIL_RESOLVE_BIN:-$ROOT/bin/model/rail-resolve.sh}" resolve --json 2>/dev/null || true)"
rail() { python3 -I -c 'import json,sys,urllib.parse as u
s=(json.loads(sys.argv[1] or "{}").get("serving") or {})
w=sys.argv[2]
if w=="port": print(u.urlparse(s.get("url") or "").port or "")
elif w=="key": print(s.get("key_ref") or "")
else: sys.exit(0 if sys.argv[3] in (s.get("models") or []) else 1)' "$RAIL" "$@"; }
catalog "llama-swap/$MODEL" || rail has "$MODEL" || {
  echo "vexa-local: --model $MODEL is not listed (llama-swap in bin/model/catalog.sh, or the rail resolver)" >&2; exit 2; }
[ -z "$ONLINE" ] || catalog "opencode-go/$ONLINE" || {
  echo "vexa-local: --online $ONLINE is not listed (opencode-go in bin/model/catalog.sh)" >&2; exit 2; }
# one place states the rail's port and key name: the resolver
PORT="${VEXA_LOCAL_MODEL_PORT:-$(rail port)}"; KEY_NAME="${VEXA_LOCAL_KEY_NAME:-$(rail key)}"
[ -n "$PORT" ] && [ -n "$KEY_NAME" ] || {
  echo "vexa-local: the rail resolver answered no port or key name (bin/model/rail-resolve.sh); set VEXA_LOCAL_MODEL_PORT and VEXA_LOCAL_KEY_NAME" >&2; exit 1; }
case "$ROUTE" in auto|local) ;; *) echo "vexa-local: --route is auto or local" >&2; exit 2 ;; esac
KEY="${VEXA_LOCAL_MODEL_KEY:-}"
[ -n "$KEY" ] || KEY="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env "$KEY_NAME" 2>/dev/null || true)"
[ -n "$KEY" ] || { echo "vexa-local: no model key in the vault under $KEY_NAME" >&2; exit 1; }
GW="${VEXA_LOCAL_GATEWAY:-$(docker network inspect "${PROJECT}_vexa" --format '{{(index .IPAM.Config 0).Gateway}}')}"
[ -n "$GW" ] || { echo "vexa-local: cannot read the gateway of ${PROJECT}_vexa" >&2; exit 1; }

saved() { sed -n "s/^$1=//p" "$C/.env" | head -1; }
SIGNIN="${SIGNIN:-$(saved OIDC_ISSUER)}"; SIGNIN_NAME="${SIGNIN_NAME:-$(saved OIDC_NAME)}"; SIGNIN_SECRET=""
SIGNIN_VIA="${SIGNIN_VIA:-$(saved OIDC_CONNECTOR)}"
if [ -n "$SIGNIN" ]; then
  [ -z "$SIGNIN_VIA" ] || allow --sign-in-connector "$SIGNIN_VIA" 'A-Za-z0-9_-'
  case "$SIGNIN" in https://*) ;; *) echo "vexa-local: --sign-in takes an https issuer" >&2; exit 2 ;; esac
  allow --sign-in "$SIGNIN" 'A-Za-z0-9._:/-'
  case "$SIGNIN_NAME" in *[$'\n\r"\'$`\\']*) echo "vexa-local: --sign-in-name has a character that is not allowed" >&2; exit 2 ;; esac
  SIGNIN_SECRET="${VEXA_LOCAL_OIDC_SECRET:-}"
  [ -n "$SIGNIN_SECRET" ] || SIGNIN_SECRET="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env VEXA_OIDC_CLIENT_SECRET 2>/dev/null || true)"
  [ -n "$SIGNIN_SECRET" ] || { echo "vexa-local: no VEXA_OIDC_CLIENT_SECRET in the vault" >&2; exit 1; }
fi

ONLINE_BASE="${OPENCODE_GO_ANTHROPIC_URL:-https://opencode.ai/inference/go/anthropic}"; ONLINE_KEY=""; CHOSEN=local
if [ -n "$ONLINE" ] && [ "$ROUTE" = auto ]; then
  ONLINE_KEY="${VEXA_LOCAL_ONLINE_KEY:-}"
  [ -n "$ONLINE_KEY" ] || ONLINE_KEY="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env OPENCODE_GO_API_KEY 2>/dev/null || true)"
  probe="${VEXA_LOCAL_ONLINE_PROBE:-}"
  if [ -z "$probe" ] && [ -n "$ONLINE_KEY" ]; then
    code="$(curl -sS -m 60 -o /dev/null -w '%{http_code}' "$ONLINE_BASE/v1/messages" \
      -H @<(printf 'Authorization: Bearer %s\n' "$ONLINE_KEY") -H 'content-type: application/json' \
      -H 'anthropic-version: 2023-06-01' -H 'x-opencode-session: vexa-probe' -A 'ymir-vexa-local/1.0' \
      -d "{\"model\":\"$ONLINE\",\"max_tokens\":16,\"messages\":[{\"role\":\"user\",\"content\":\"ok\"}]}" 2>/dev/null || true)"
    [ "$code" = 200 ] && probe=up || probe="down (HTTP ${code:-none})"
  fi
  if [ "$probe" = up ]; then CHOSEN=online
  else echo "vexa-local: FALLBACK to the local rail: online route ${probe:-has no key}" >&2; fi
fi

sed 's/--mount=type=cache,target=[^ ]* \\$/\\/' "$DIR/core/meetings/services/transcription/Dockerfile.cpu" \
  > "$C/Dockerfile.transcription-ymir"

umask 077
[ -f "$C/.env.before-ymir" ] || cp "$C/.env" "$C/.env.before-ymir"
chmod 600 "$C/.env" "$C/.env.before-ymir"
C="$C" MODEL="$MODEL" OWNER="$OWNER" STT="$STT" KEY="$KEY" GW="$GW" TAG="$TAG" \
RAIL_PORT="$PORT" CHOSEN="$CHOSEN" ONLINE="$ONLINE" ONLINE_BASE="$ONLINE_BASE" \
ONLINE_KEY="$ONLINE_KEY" SIGNIN="$SIGNIN" SIGNIN_NAME="$SIGNIN_NAME" SIGNIN_SECRET="$SIGNIN_SECRET" SIGNIN_VIA="$SIGNIN_VIA" python3 -I - <<'PY'
import os, re, secrets
e = os.environ
c = e["C"]

services, inside = [], False
for line in open(f"{c}/docker-compose.yml"):
    if re.match(r"^[A-Za-z]", line):
        inside = line.startswith("services:")
    elif inside:
        m = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", line)
        if m:
            services.append(m.group(1))
STT_SERVICE = "transcription"  # a service name on the stack's own network, never a host
label = f"    labels:\n      ymir.owner: {e['OWNER']}\n      ymir.service: vexa\n"
out = "# Written by systems/snotra/services/vexa/vexa-local.sh. Raise with that script's `up`.\nservices:\n"
signin = ""
if e["SIGNIN"]:
    signin = f"    image: vexaai/v012-terminal:{e['TAG']}-ymir\n    environment:\n" + "".join(
        f"      - {k}=${{{k}}}\n" for k in ("OIDC_ISSUER", "OIDC_CLIENT_ID", "OIDC_CLIENT_SECRET", "OIDC_NAME", "OIDC_CONNECTOR", "NEXTAUTH_URL"))
out += "".join(f"  {s}:\n{label}" + (signin if s == "terminal" else "") for s in services)
out += f"""  {STT_SERVICE}:
    image: vexaai/v012-transcription-cpu:{e['TAG']}-ymir
    environment:
      - MODEL_SIZE={e['STT']}
      - DEVICE=cpu
      - COMPUTE_TYPE=int8
      - CPU_THREADS=8
      - HF_HUB_DISABLE_XET=1
      - API_TOKEN=${{TRANSCRIPTION_SERVICE_TOKEN}}
    volumes:
      - transcription-models:/app/models
    restart: unless-stopped
    networks: [vexa]
    mem_limit: 4g
{label}volumes:
  transcription-models:
"""
open(f"{c}/docker-compose.ymir.yml", "w").write(out)

env = open(f"{c}/.env").read()
def get(k):
    m = re.search(rf"(?m)^{k}=(.*)$", env)
    return m.group(1) if m else ""
rail = f"http://{e['GW']}:{e['RAIL_PORT']}"
values = {
    "TRANSCRIPTION_SERVICE_URL": f"http://{STT_SERVICE}:8000",
    "TRANSCRIPTION_SERVICE_TOKEN": get("TRANSCRIPTION_SERVICE_TOKEN") or secrets.token_hex(24),
    "BROWSER_IMAGE": f"vexaai/vexa-bot:{e['TAG']}-ymir",
    "AGENT_WORKER_IMAGE": f"vexaai/v012-agent-worker:{e['TAG']}-ymir",
    # Agent chat in v0.12 always dispatches the claude-code harness, whatever VEXA_RUNNER says,
    # so the local rail is given to it through its Anthropic-compatible door.
    "ANTHROPIC_BASE_URL": rail,
    "ANTHROPIC_AUTH_TOKEN": e["KEY"],
    "VEXA_LLM_BASE_URL": rail + "/v1",
    "VEXA_LLM_API_KEY": e["KEY"],
}
for k in ("ANTHROPIC_MODEL", "ANTHROPIC_DEFAULT_OPUS_MODEL", "ANTHROPIC_DEFAULT_SONNET_MODEL",
          "ANTHROPIC_DEFAULT_HAIKU_MODEL", "VEXA_LLM_MODEL", "VEXA_AGENT_MODEL", "VEXA_MEETING_MODEL"):
    values[k] = e["MODEL"]
if e["SIGNIN"]:
    values.update({"OIDC_ISSUER": e["SIGNIN"], "OIDC_CLIENT_ID": "vexa", "OIDC_CLIENT_SECRET": e["SIGNIN_SECRET"],
                   "OIDC_NAME": e["SIGNIN_NAME"], "OIDC_CONNECTOR": e["SIGNIN_VIA"],
                   "NEXTAUTH_URL": get("NEXTAUTH_URL") or f"http://localhost:{get('TERMINAL_PORT') or '13000'}"})
if e["CHOSEN"] == "online":
    for k in values:
        if k.endswith("_MODEL") or k.startswith("ANTHROPIC_DEFAULT_"):
            values[k] = e["ONLINE"]
    values.update({"ANTHROPIC_BASE_URL": e["ONLINE_BASE"], "ANTHROPIC_AUTH_TOKEN": e["ONLINE_KEY"],
                   "VEXA_LLM_BASE_URL": "", "VEXA_LLM_API_KEY": "", "VEXA_LLM_MODEL": ""})
for k, v in values.items():
    env, n = re.subn(rf"(?m)^{k}=.*$", lambda _: f"{k}={v}", env)
    if not n:
        env = env.rstrip("\n") + f"\n{k}={v}\n"
open(f"{c}/.env", "w").write(env)
print(f"vexa-local: rendered {len(services)} labelled services + transcription; route {e['CHOSEN']}, model {e['ONLINE'] if e['CHOSEN'] == 'online' else e['MODEL']}")
PY
