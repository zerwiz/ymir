#!/usr/bin/env bash
# vexa-local.sh render, proven on a throwaway checkout: no Docker, no vault, no network.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUT="$HERE/../services/vexa/vexa-local.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }

C="$T/vexa/deploy/compose"
mkdir -p "$C" "$T/vexa/core/meetings/services/transcription"
printf 'services:\n  redis:\n    image: r\n  gateway:\n    image: g\nvolumes:\n  data:\n' > "$C/docker-compose.yml"
printf 'COMPOSE_PROJECT_NAME=demo\nIMAGE_TAG=v012\nTRANSCRIPTION_SERVICE_URL=\nANTHROPIC_BASE_URL=\n' > "$C/.env"
chmod 664 "$C/.env"
printf 'FROM x\nRUN --mount=type=cache,target=/root/.cache/uv \\\n    uv sync\n' \
  > "$T/vexa/core/meetings/services/transcription/Dockerfile.cpu"

run() { VEXA_LOCAL_MODEL_KEY=test-key-123 VEXA_LOCAL_GATEWAY=192.0.2.1 bash "$SUT" render "$T/vexa" --model m1 --owner seat1 2>&1; }
out="$(run)"; rc=$?
ok "render exits 0" '[ "$rc" = 0 ]'
ok "the key is never printed" '! grep -q test-key-123 <<<"$out"'
ok "every service and the STT unit carry the owner label" '[ "$(grep -c "ymir.owner: seat1" "$C/docker-compose.ymir.yml")" = 3 ]'
ok "the STT unit publishes no host port" '! grep -q "ports:" "$C/docker-compose.ymir.yml"'
ok ".env is mode 600" '[ "$(stat -c %a "$C/.env")" = 600 ]'
ok "the old .env is kept" 'grep -q "^TRANSCRIPTION_SERVICE_URL=$" "$C/.env.before-ymir"'
ok "transcription is pointed at the unit" 'grep -qx "TRANSCRIPTION_SERVICE_URL=.*transcription:8000" "$C/.env"'
ok "chat is pointed at the local rail" 'grep -qx "ANTHROPIC_BASE_URL=.*192.0.2.1:8080" "$C/.env"'
ok "the cache mount is gone" '! grep -q -- "--mount" "$C/Dockerfile.transcription-ymir" && grep -q "uv sync" "$C/Dockerfile.transcription-ymir"'
token="$(grep ^TRANSCRIPTION_SERVICE_TOKEN= "$C/.env")"; run >/dev/null
ok "a second render keeps the token and adds no duplicate" \
  '[ "$(grep ^TRANSCRIPTION_SERVICE_TOKEN= "$C/.env")" = "$token" ] && [ "$(grep -c ^ANTHROPIC_BASE_URL= "$C/.env")" = 1 ]'
route() { VEXA_LOCAL_MODEL_KEY=test-key-123 VEXA_LOCAL_GATEWAY=192.0.2.1 VEXA_LOCAL_ONLINE_KEY=online-key-456 \
  VEXA_LOCAL_ONLINE_PROBE="$1" bash "$SUT" render "$T/vexa" --model m1 --online o1 --owner seat1 "${@:2}" 2>&1; }
out="$(route up)"
ok "online first: a live route is taken" 'grep -qx "ANTHROPIC_MODEL=o1" "$C/.env" && grep -q "^ANTHROPIC_BASE_URL=.*opencode.ai" "$C/.env"'
ok "the online key is never printed" '! grep -q online-key-456 <<<"$out"'
out="$(route down)"
ok "a dead online route falls back to the local rail, and says so" 'grep -q FALLBACK <<<"$out" && grep -qx "ANTHROPIC_MODEL=m1" "$C/.env"'
route up --route local >/dev/null
ok "--route local never goes online" 'grep -qx "ANTHROPIC_MODEL=m1" "$C/.env" && ! grep -q online-key-456 "$C/.env"'
ok "no model is a refusal" '! bash "$SUT" render "$T/vexa" >/dev/null 2>&1'
ok "a folder that is no install is a refusal" '! bash "$SUT" render "$T" --model m1 >/dev/null 2>&1'
[ "$fails" = 0 ] || exit 1
