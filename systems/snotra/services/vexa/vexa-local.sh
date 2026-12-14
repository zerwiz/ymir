#!/usr/bin/env bash
# vexa-local.sh — wire a local Vexa v0.12 compose install to the house's own transcription and model door.
#
#   vexa-local.sh render <vexa-checkout> --model <id> [--owner <name>] [--stt-model small]
#   vexa-local.sh up     <vexa-checkout>                 build the labelled images and raise the stack
#
# render writes only inside <vexa-checkout>/deploy/compose (which Vexa's own installer made):
#   docker-compose.ymir.yml        ymir.owner / ymir.service labels on every service, and the
#                                  transcription unit (no host port; reached on the stack's network)
#   Dockerfile.transcription-ymir  upstream's CPU Dockerfile without the BuildKit-only cache mount
#   .env                           transcription, images and model door (backup: .env.before-ymir)
# The model key is read from the vault by NAME (VEXA_LOCAL_KEY_NAME, default LLAMA_SWAP_API_KEY) and
# goes into .env (mode 600) only. It is never printed.
# Seams for tests: VEXA_LOCAL_MODEL_KEY (the key), VEXA_LOCAL_GATEWAY (the host as containers see it).
set -euo pipefail
usage() { sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
case "${1-}" in -h|--help) usage; exit 0 ;; render|up) ;; *) usage >&2; exit 2 ;; esac

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
VERB="$1"; DIR="${2-}"; shift; shift || true
MODEL=""; OWNER="${YMIR_SEAT:-unnamed}"; STT="small"
while [ $# -gt 0 ]; do case "$1" in
  --model) MODEL="${2-}"; shift 2 ;;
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
  for img in vexa-bot v012-agent-worker; do   # containers the runtime spawns inherit the image's labels
    printf 'FROM vexaai/%s:%s\nLABEL ymir.owner="%s" ymir.service=vexa\n' "$img" "$TAG" \
      "$(sed -n 's/^      ymir\.owner: //p' "$C/docker-compose.ymir.yml" | head -1)" \
      | docker build -q -t "vexaai/$img:$TAG-ymir" - >/dev/null
  done
  docker build -q -f "$C/Dockerfile.transcription-ymir" -t "vexaai/v012-transcription-cpu:$TAG" "$DIR" >/dev/null
  cd "$C" && exec docker compose -p "$PROJECT" -f docker-compose.yml -f docker-compose.ymir.yml up -d
fi

[ -n "$MODEL" ] || { echo "vexa-local: --model <id> is required (bin/model/catalog.sh lists what is served)" >&2; exit 2; }
case "$OWNER" in *[!A-Za-z0-9._-]*|"") echo "vexa-local: --owner takes letters, digits, . _ -" >&2; exit 2 ;; esac
KEY="${VEXA_LOCAL_MODEL_KEY:-}"
[ -n "$KEY" ] || KEY="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env "${VEXA_LOCAL_KEY_NAME:-LLAMA_SWAP_API_KEY}" 2>/dev/null || true)"
[ -n "$KEY" ] || { echo "vexa-local: no model key in the vault under ${VEXA_LOCAL_KEY_NAME:-LLAMA_SWAP_API_KEY}" >&2; exit 1; }
GW="${VEXA_LOCAL_GATEWAY:-$(docker network inspect "${PROJECT}_vexa" --format '{{(index .IPAM.Config 0).Gateway}}')}"
[ -n "$GW" ] || { echo "vexa-local: cannot read the gateway of ${PROJECT}_vexa" >&2; exit 1; }

sed 's/--mount=type=cache,target=[^ ]* \\$/\\/' "$DIR/core/meetings/services/transcription/Dockerfile.cpu" \
  > "$C/Dockerfile.transcription-ymir"

umask 077
[ -f "$C/.env.before-ymir" ] || cp "$C/.env" "$C/.env.before-ymir"
chmod 600 "$C/.env" "$C/.env.before-ymir"
C="$C" MODEL="$MODEL" OWNER="$OWNER" STT="$STT" KEY="$KEY" GW="$GW" TAG="$TAG" \
RAIL_PORT="${VEXA_LOCAL_MODEL_PORT:-8080}" python3 -I - <<'PY'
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
for k, v in values.items():
    env, n = re.subn(rf"(?m)^{k}=.*$", lambda _: f"{k}={v}", env)
    if not n:
        env = env.rstrip("\n") + f"\n{k}={v}\n"
open(f"{c}/.env", "w").write(env)
print(f"vexa-local: rendered {len(services)} labelled services + transcription; model {e['MODEL']}")
PY
