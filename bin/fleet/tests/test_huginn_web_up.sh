#!/usr/bin/env bash
# test_huginn_web_up.sh — plan 444 (P-0149): `huginn-web.sh up` writes the container-law override it
# needs and raises SearXNG through the house search door, instead of refusing for ever.
# Usage: test_huginn_web_up.sh      Exit: 0 all pass · 1 a failure.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
H="$HERE/../huginn-web.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T" "${WORK:-}"' EXIT
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
GDIR="$(cd "$(git -C "$ROOT" rev-parse --git-dir)" && pwd)"
WORK="$(mktemp -d "$GDIR/huginn-test.XXXXXX")"
FC="$WORK/fc"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }
mkdir -p "$T/bin" "$FC" "$T/state" "$T/home"
cat >"$FC/docker-compose.yaml" <<'Y'
services:
  api:
    build: apps/api
  redis:
    image: redis:alpine
Y
cat >"$T/bin/docker" <<S
#!/bin/sh
echo "\$*" >>"$T/docker.log"
case "\$*" in
  *"inspect ymir-searxng --format"*) echo '{"firecrawl_backend":{}}'; exit 0 ;;
  "inspect ymir-searxng") [ -f "$T/state/created" ] && echo '{}' || exit 1 ;;
  *"run -d --name ymir-searxng"*) touch "$T/state/created" "$T/state/sx"; exit 0 ;;
  "start ymir-searxng") touch "$T/state/created" "$T/state/sx"; exit 0 ;;
  *"compose"*"up -d"*) touch "$T/state/up"; exit 0 ;;
  *"compose"*"config --services"*) printf 'api\nredis\n'; exit 0 ;;
  *"network inspect"*) exit 0 ;;
esac
exit 0
S
cat >"$T/bin/curl" <<S
#!/bin/sh
case "\$*" in
  *"/search?q="*) [ -f "$T/state/sx" ] && echo 200 || echo 000 ;;
  *"-w %{http_code}"*) [ -f "$T/state/up" ] && echo 200 || echo 000 ;;
  *) echo '{"success":true,"data":[{"url":"x"}]}' ;;
esac
exit 0
S
chmod +x "$T/bin/docker" "$T/bin/curl"
run() { env PATH="$T/bin:$PATH" YMIR_HOME="$T/home" YMIR_FIRECRAWL_DIR="$FC" \
        YMIR_FIRECRAWL_URL=http://127.0.0.1:9 YMIR_SEARXNG_URL=http://127.0.0.1:9 bash "$H" "$@" 2>&1; }

out="$(run up)"; rc=$?
t "up succeeds without a pre-existing compose override" [ "$rc" -eq 0 ]
ov="$FC/docker-compose.override.yml"
t "the override is written in the main checkout" [ -f "$ov" ]
t "the override gives every service restart: unless-stopped" bash -c '[ "$(grep -c "^    restart: unless-stopped$" "$0")" = 2 ]' "$ov"
t "the override labels every service with ymir.owner" bash -c '[ "$(grep -c "^      ymir.owner: \"firecrawl\"$" "$0")" = 2 ]' "$ov"
t "the override names both services" bash -c 'grep -q "^  api:" "$0" && grep -q "^  redis:" "$0"' "$ov"
t "the missing SearXNG was raised through the search door" [ -f "$T/state/created" ]
t "up ends ready" grep -q 'ready — Firecrawl answers' <<<"$out"

printf '# keep me\nyour-override: yes\n\nservices:\n  api:\n    labels:\n      ymir.owner: firecrawl\n' >"$ov"
before="$(cat "$ov")"
run up >/dev/null 2>&1 || true
t "an existing override that already carries ymir.owner is kept" bash -c '[ "$1" = "$2" ]' _ "$before" "$(cat "$ov")"

printf 'test_huginn_web_up: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
