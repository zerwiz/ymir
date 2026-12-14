#!/usr/bin/env bash
# vexa-local.sh, proven on a throwaway checkout: no Docker, no vault, no network, no notices.
# Docker, the model catalogue and the rail resolver are stubs; the home is an empty temp folder.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SUT="$HERE/../services/vexa/vexa-local.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

mkdir -p "$T/bin" "$T/home"
printf '#!/bin/sh\ncase "$1 $2" in "--has llama-swap/m1"|"--has opencode-go/o1") exit 0 ;; esac\nexit 1\n' > "$T/bin/catalog"
printf '#!/bin/sh\necho %s\n' "'{\"serving\":{\"url\":\"https://rail.example:9999/v1\",\"key_ref\":\"STUB_KEY_REF\",\"models\":[\"m2\"]}}'" > "$T/bin/rail"
printf '#!/bin/sh\necho "$*" >> "%s/docker.log"\ncat >/dev/null 2>&1 </dev/stdin || true\n' "$T" > "$T/bin/docker"
chmod +x "$T/bin/"*
export YMIR_HOME="$T/home" YMIR_LOUD_STOP_NOTIFY=0 YMIR_CATALOG_BIN="$T/bin/catalog" YMIR_RAIL_RESOLVE_BIN="$T/bin/rail"
unset YMIR_SEAT VEXA_LOCAL_MODEL_PORT VEXA_LOCAL_KEY_NAME OPENCODE_GO_ANTHROPIC_URL

install_at() {  # a fresh fake install under $1
  local c="$1/deploy/compose"
  mkdir -p "$c" "$1/core/meetings/services/transcription"
  printf 'services:\n  redis:\n    image: r\n  gateway:\n    image: g\nvolumes:\n  data:\n' > "$c/docker-compose.yml"
  printf 'COMPOSE_PROJECT_NAME=demo\nIMAGE_TAG=v012\nTRANSCRIPTION_SERVICE_URL=\nANTHROPIC_BASE_URL=\n' > "$c/.env"
  chmod 664 "$c/.env"
  printf 'FROM x\nRUN --mount=type=cache,target=/root/.cache/uv \\\n    uv sync\n' > "$1/core/meetings/services/transcription/Dockerfile.cpu"
}
install_at "$T/vexa"; C="$T/vexa/deploy/compose"

base() { VEXA_LOCAL_MODEL_KEY=test-key-123 VEXA_LOCAL_GATEWAY=192.0.2.1 bash "$SUT" "$@" 2>&1; }
run() { base render "$T/vexa" --model m1 --owner seat1 "$@"; }
refused() { local before after; before="$(cat "$C/.env")"; ! base "$@" >"$T/out"; local r=$?; after="$(cat "$C/.env")"; [ "$r" = 0 ] && [ "$before" = "$after" ]; }

out="$(run)"; rc=$?
ok "render exits 0" '[ "$rc" = 0 ]'
ok "the key is never printed" '! grep -q test-key-123 <<<"$out"'
ok "every service and the STT unit carry the owner label" '[ "$(grep -c "ymir.owner: seat1" "$C/docker-compose.ymir.yml")" = 3 ]'
ok "the STT unit publishes no host port" '! grep -q "ports:" "$C/docker-compose.ymir.yml"'
ok ".env is mode 600" '[ "$(mode "$C/.env")" = 600 ]'
ok "the old .env is kept" 'grep -q "^TRANSCRIPTION_SERVICE_URL=$" "$C/.env.before-ymir"'
ok "transcription is pointed at the unit" 'grep -qx "TRANSCRIPTION_SERVICE_URL=.*transcription:8000" "$C/.env"'
ok "the rail port comes from the resolver" 'grep -qx "ANTHROPIC_BASE_URL=.*192.0.2.1:9999" "$C/.env"'
ok "the cache mount is gone" '! grep -q -- "--mount" "$C/Dockerfile.transcription-ymir" && grep -q "uv sync" "$C/Dockerfile.transcription-ymir"'
token="$(grep ^TRANSCRIPTION_SERVICE_TOKEN= "$C/.env")"; run >/dev/null
ok "a second render keeps the token and adds no duplicate" \
  '[ "$(grep ^TRANSCRIPTION_SERVICE_TOKEN= "$C/.env")" = "$token" ] && [ "$(grep -c ^ANTHROPIC_BASE_URL= "$C/.env")" = 1 ]'

nokey="$(VEXA_LOCAL_GATEWAY=192.0.2.1 bash "$SUT" render "$T/vexa" --model m1 --owner seat1 2>&1)"
ok "the key name comes from the resolver" 'grep -q STUB_KEY_REF <<<"$nokey"'
ok "a model the resolver serves is accepted" 'base render "$T/vexa" --model m2 --owner seat1 >/dev/null'

route() { VEXA_LOCAL_ONLINE_KEY=online-key-456 VEXA_LOCAL_ONLINE_PROBE="$1" \
  OPENCODE_GO_ANTHROPIC_URL=https://online.example/anthropic run --online o1 "${@:2}"; }
out="$(route up)"
ok "online first: a live route is taken, at the configured base" \
  'grep -qx "ANTHROPIC_MODEL=o1" "$C/.env" && grep -qx "ANTHROPIC_BASE_URL=https://online.example/anthropic" "$C/.env"'
ok "the online key is never printed" '! grep -q online-key-456 <<<"$out"'
out="$(route down)"
ok "a dead online route falls back to the local rail, and says so" 'grep -q FALLBACK <<<"$out" && grep -qx "ANTHROPIC_MODEL=m1" "$C/.env"'
route up --route local >/dev/null
ok "--route local never goes online" 'grep -qx "ANTHROPIC_MODEL=m1" "$C/.env" && ! grep -q online-key-456 "$C/.env"'

ok "no model is a refusal" 'refused render "$T/vexa" --owner seat1'
ok "a folder that is no install is a refusal" '! base render "$T" --model m1 --owner seat1 >/dev/null'
ok "no owner is a refusal that names both settings" \
  'refused render "$T/vexa" --model m1 && grep -q -- "--owner" "$T/out" && grep -q YMIR_SEAT "$T/out"'
ok "YMIR_SEAT names the owner" 'YMIR_SEAT=seat2 base render "$T/vexa" --model m1 >/dev/null && grep -q "ymir.owner: seat2" "$C/docker-compose.ymir.yml"'
ok "an unlisted local model is a refusal that names it" 'refused render "$T/vexa" --model nope --owner seat1 && grep -q nope "$T/out"'
ok "an unlisted online model is a refusal that names it" 'refused render "$T/vexa" --model m1 --online nope2 --owner seat1 && grep -q nope2 "$T/out"'
ok "a newline in --model is refused" 'refused render "$T/vexa" --model "$(printf "m1\nX=1")" --owner seat1 && grep -q "not allowed" "$T/out"'
ok "a quote in --online is refused" 'refused render "$T/vexa" --model m1 --online "o1\"" --owner seat1 && grep -q "not allowed" "$T/out"'
ok "a newline in --stt-model is refused" 'refused render "$T/vexa" --model m1 --stt-model "$(printf "small\n  x: y")" --owner seat1 && grep -q "not allowed" "$T/out"'

run >/dev/null; : > "$T/docker.log"; PATH="$T/bin:$PATH" bash "$SUT" up "$T/vexa" >/dev/null 2>&1 </dev/null
ok "the transcription image is built under our tag with both labels" \
  'grep "^build .*Dockerfile.transcription-ymir" "$T/docker.log" | grep -q -- "--label ymir.owner=seat1 --label ymir.service=vexa -t vexaai/v012-transcription-cpu:v012-ymir"'
ok "compose runs that tag" 'grep -qx "    image: vexaai/v012-transcription-cpu:v012-ymir" "$C/docker-compose.ymir.yml"'

install_at "$T/sso"; SC="$T/sso/deploy/compose"
printf 'services:\n  terminal:\n    image: t\n' > "$SC/docker-compose.yml"
sso() { VEXA_LOCAL_OIDC_SECRET=sso-secret-789 base render "$T/sso" --model m1 --owner seat1 "$@"; }
out="$(sso --sign-in https://issuer.example/dex --sign-in-name House)"
ok "sign-in gives the web page its own image and issuer" \
  'grep -qx "    image: vexaai/v012-terminal:v012-ymir" "$SC/docker-compose.ymir.yml" && grep -qx "OIDC_ISSUER=https://issuer.example/dex" "$SC/.env"'
ok "the sign-in secret is never printed" '! grep -q sso-secret-789 <<<"$out"'
sso >/dev/null
ok "a later render keeps the sign-in" 'grep -q "OIDC_ISSUER" "$SC/docker-compose.ymir.yml"'
sso --sign-in-connector gate >/dev/null
ok "a named connector reaches the web page" \
  'grep -qx "OIDC_CONNECTOR=gate" "$SC/.env" && grep -q "OIDC_CONNECTOR=" "$SC/docker-compose.ymir.yml"'
sso >/dev/null
ok "a later render keeps the connector" 'grep -qx "OIDC_CONNECTOR=gate" "$SC/.env"'
ok "a connector id with a quote is refused" '! sso --sign-in-connector "ga\"te" >/dev/null'
ok "a plain-http issuer is refused" '! sso --sign-in issuer.example >/dev/null'

install_at "$T/broken"; rm "$T/broken/core/meetings/services/transcription/Dockerfile.cpu"
out="$(base render "$T/broken" --model m1 --owner seat1)"
ok "a failed step says where it stopped" 'grep -q "vexa-local: stopped at line" <<<"$out"'
ok "a gate runs this test" 'grep -rq "test_vexa_local.sh" "$ROOT/bin/gates/checks.d"'
[ "$fails" = 0 ] || exit 1
