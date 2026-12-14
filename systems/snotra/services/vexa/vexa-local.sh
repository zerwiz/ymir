#!/usr/bin/env bash
# vexa-local.sh — wire a local Vexa v0.12 compose install to the house's own transcription and model door.
#
#   vexa-local.sh render <vexa-checkout> --model <local-id> [--online <opencode-go model>]
#                        [--route auto|local] [--owner <name>] [--stt-model small]
#   vexa-local.sh up     <vexa-checkout>                 build the labelled images and raise the stack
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
# The model key is read from the vault by NAME (VEXA_LOCAL_KEY_NAME, default LLAMA_SWAP_API_KEY) and
# goes into .env (mode 600) only. It is never printed.
# Seams for tests: VEXA_LOCAL_MODEL_KEY (the key), VEXA_LOCAL_GATEWAY (the host as containers see it).
set -euo pipefail
usage() { sed -n '2,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
case "${1-}" in -h|--help) usage; exit 0 ;; render|up) ;; *) usage >&2; exit 2 ;; esac

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
VERB="$1"; DIR="${2-}"; shift; shift || true
MODEL=""; ONLINE=""; ROUTE="auto"; OWNER="${YMIR_SEAT:-unnamed}"; STT="small"
while [ $# -gt 0 ]; do case "$1" in
  --model) MODEL="${2-}"; shift 2 ;;
  --online) ONLINE="${2-}"; shift 2 ;;
  --route) ROUTE="${2-}"; shift 2 ;;
  --owner) OWNER="${2-}"; shift 2 ;;
  --stt-model) STT="${2-}"; shift 2 ;;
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
  docker build -q -f "$C/Dockerfile.transcription-ymir" -t "vexaai/v012-transcription-cpu:$TAG" "$DIR" >/dev/null
  cd "$C" && exec docker compose -p "$PROJECT" -f docker-compose.yml -f docker-compose.ymir.yml up -d
fi

[ -n "$MODEL" ] || { echo "vexa-local: --model <id> is required (bin/model/catalog.sh lists what is served)" >&2; exit 2; }
case "$OWNER" in *[!A-Za-z0-9._-]*|"") echo "vexa-local: --owner takes letters, digits, . _ -" >&2; exit 2 ;; esac
case "$ROUTE" in auto|local) ;; *) echo "vexa-local: --route is auto or local" >&2; exit 2 ;; esac
KEY="${VEXA_LOCAL_MODEL_KEY:-}"
[ -n "$KEY" ] || KEY="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env "${VEXA_LOCAL_KEY_NAME:-LLAMA_SWAP_API_KEY}" 2>/dev/null || true)"
[ -n "$KEY" ] || { echo "vexa-local: no model key in the vault under ${VEXA_LOCAL_KEY_NAME:-LLAMA_SWAP_API_KEY}" >&2; exit 1; }
GW="${VEXA_LOCAL_GATEWAY:-$(docker network inspect "${PROJECT}_vexa" --format '{{(index .IPAM.Config 0).Gateway}}')}"
[ -n "$GW" ] || { echo "vexa-local: cannot read the gateway of ${PROJECT}_vexa" >&2; exit 1; }

ONLINE_BASE="https://opencode.ai/inference/go/anthropic"; ONLINE_KEY=""; CHOSEN=local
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
RAIL_PORT="${VEXA_LOCAL_MODEL_PORT:-8080}" CHOSEN="$CHOSEN" ONLINE="$ONLINE" ONLINE_BASE="$ONLINE_BASE" \
ONLINE_KEY="$ONLINE_KEY" python3 -I - <<'PY'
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
out += "".join(f"  {s}:\n{label}" for s in services)
out += f"""  {STT_SERVICE}:
    image: vexaai/v012-transcription-cpu:{e['TAG']}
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
