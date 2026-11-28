#!/usr/bin/env bash
# ymir-marketing-stack.sh — the marketing stack, provisionable on ANY computer.
#
# Stands up the Allfather's marketing techstack as a user-space Docker Compose
# set: Mautic (email automation), Postiz (social publishing), Activepieces
# (workflow), and — with --with-forgejo — Forgejo (local git issues & PRs).
# Every Eindri (Bragi for marketing, Sindri for git) can run this for another
# user; nothing here assumes the server. Ports are env-virtualized so two
# stacks never collide on one host.
#
#   bin/desktop/ymir-marketing-stack.sh up [--with-forgejo] [--dir DIR]
#                                    [--name NAME] [--host-port P]
#   bin/desktop/ymir-marketing-stack.sh status [--dir DIR]
#   bin/desktop/ymir-marketing-stack.sh down [--dir DIR]
#   bin/desktop/ymir-marketing-stack.sh doors [--dir DIR]     # where each service lives
#
# Config: env vars (see below) or $YMIR_HOME/config/marketing-stack.env.
# OSS engines only — Mautic 7 (Apache), Postiz, Activepieces, Forgejo.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'ymir-marketing-stack.sh — the marketing stack, provisionable on ANY computer.'; exit 0 ;; esac; fi
set -u
# The ONE resolver (Rule 07): env -> the recorded choice -> the one default.
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  _yh="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
  for _i in 1 2 3 4 5; do
    [ -n "$_yh" ] || break
    if [ -r "$_yh/bin/vault/hoard-lib.sh" ]; then . "$_yh/bin/vault/hoard-lib.sh"; YMIR_HOARD_LIB_LOADED=1; break; fi
    if [ -r "$_yh/hoard-lib.sh" ]; then . "$_yh/hoard-lib.sh"; YMIR_HOARD_LIB_LOADED=1; break; fi
    _yh="$(cd "$_yh/.." 2>/dev/null && pwd)"
  done
  unset _yh _i
fi
if [ -z "${YMIR_HOME:-}" ] && command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"

# The home the operator chose — one answer, never drift (Rule 04/07).
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  _yr="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _yc in "$_yr/hoard-lib.sh" "$_yr/../vault/hoard-lib.sh" "$_yr/../../vault/hoard-lib.sh"; do
    [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yr _yc
fi
hoard_root _HOME
hoard_state_dir _STATE

# ---- config resolution: env first, then the home's file ---------------------
CONF_ENV="$_HOME/config/marketing-stack.env"
[ -r "$CONF_ENV" ] && . "$CONF_ENV"

ACTION="${1:-up}"; shift || true
WITH_FORGEJO=0; DIR="${YMIR_MARKETING_STACK_DIR:-$_STATE/marketing-stack}"
NAME="${MARKETING_STACK_NAME:-marketing}"
HOST_PORT="${MARKETING_STACK_HOST_PORT:-8001}"
while [ $# -gt 0 ]; do
  case "$1" in
    --with-forgejo) WITH_FORGEJO=1; shift ;;
    --dir) DIR=${2-}; [ $# -ge 2 ] && shift 2 || shift ;;
    --name) NAME=${2-}; [ $# -ge 2 ] && shift 2 || shift ;;
    --host-port) HOST_PORT=${2-}; [ $# -ge 2 ] && shift 2 || shift ;;
    *) printf 'error: unknown flag %s\nhelp: ymir-marketing-stack.sh up|status|down|doors [--with-forgejo] [--dir DIR] [--host-port P]\n' "$1" >&2; exit 2 ;;
  esac
done

# ---- secrets: generated once, kept in the home, never inline -----------------
SECRETS="$DIR/.secrets.env"
gen_secret() { head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n' | head -c 40; }
if [ ! -f "$SECRETS" ]; then
  mkdir -p "$DIR"
  {
    echo "MAUTIC_DB_PASSWORD=$(gen_secret)"
    echo "POSTIZ_DB_PASSWORD=$(gen_secret)"
    echo "POSTIZ_JWT_SECRET=$(gen_secret)"
    echo "AP_POSTGRES_PASSWORD=$(gen_secret)"
    echo "FORGEJO_DB_PASSWORD=$(gen_secret)"
    echo "FORGEJO_SECRET_KEY=$(gen_secret)"
  } >"$SECRETS"
  chmod 600 "$SECRETS"
fi
. "$SECRETS"

MAUTIC_PORT="${MAUTIC_PORT:-$HOST_PORT}"
POSTIZ_PORT="${POSTIZ_PORT:-$((HOST_PORT + 2))}"
AP_PORT="${AP_PORT:-$((HOST_PORT + 4))}"
FORGEJO_PORT="${FORGEJO_PORT:-$((HOST_PORT + 6))}"

STRATEGY="compose"

# ---- the compose file, rendered fresh each run -------------------------------
render_compose() {
  local forgejo_services="" forgejo_volumes=""
  if [ "$WITH_FORGEJO" = 1 ]; then
    forgejo_services='
  forgejo:
    image: codeberg.org/forgejo/forgejo:16
    container_name: "'"$NAME"'-forgejo"
    restart: unless-stopped
    environment:
      FORGEJO__server__ROOT_URL: "http://127.0.0.1:'"$FORGEJO_PORT"'/"
      FORGEJO__server__HTTP_PORT: "3000"
      FORGEJO__database__DB_TYPE: postgres
      FORGEJO__database__HOST: forgejo-db
      FORGEJO__database__NAME: forgejo
      FORGEJO__database__USER: forgejo
      FORGEJO__database__PASSWD: '"$FORGEJO_DB_PASSWORD"'
    ports:
      - "127.0.0.1:'"$FORGEJO_PORT"':3000"
    volumes:
      - forgejo-data:/data
    depends_on:
      forgejo-db:
        condition: service_started

  forgejo-db:
    image: postgres:16-alpine
    container_name: "'"$NAME"'-forgejo-db"
    restart: unless-stopped
    environment:
      POSTGRES_DB: forgejo
      POSTGRES_USER: forgejo
      POSTGRES_PASSWORD: '"$FORGEJO_DB_PASSWORD"'
    volumes:
      - forgejo-db:/var/lib/postgresql/data
'
    forgejo_volumes='  forgejo-data:
  forgejo-db:'
  fi
  cat >"$DIR/docker-compose.yml" <<EOF
# generated by ymir-marketing-stack.sh ($(date -u +%Y-%m-%dT%H:%M:%SZ))
# OSS engines: mautic/mautic:7 · ghcr.io/gitroomhq/postiz-app · ghcr.io/activepieces/activepieces · codeberg.org/forgejo/forgejo
services:
  ${NAME}-mautic-web:
    image: mautic/mautic:7.0.1-apache
    container_name: "${NAME}-mautic-web"
    restart: unless-stopped
    ports:
      - "127.0.0.1:${MAUTIC_PORT}:80"
    environment:
      MAUTIC_DB_HOST: ${NAME}-mautic-db
      MAUTIC_DB_PORT: "3306"
      MAUTIC_DB_DATABASE: mautic
      MAUTIC_DB_USER: mautic
      MAUTIC_DB_PASSWORD: ${MAUTIC_DB_PASSWORD}
      DOCKER_MAUTIC_ROLE: mautic_web
      DOCKER_MAUTIC_RUN_MIGRATIONS: "true"
    volumes:
      - mautic-config:/var/www/html/config
      - mautic-logs:/var/www/html/var/logs
      - mautic-media-files:/var/www/html/docroot/media/files
      - mautic-media-images:/var/www/html/docroot/media/images
    depends_on:
      ${NAME}-mautic-db:
        condition: service_healthy

  ${NAME}-mautic-worker:
    image: mautic/mautic:7.0.1-apache
    container_name: "${NAME}-mautic-worker"
    restart: unless-stopped
    environment:
      MAUTIC_DB_HOST: ${NAME}-mautic-db
      MAUTIC_DB_PORT: "3306"
      MAUTIC_DB_DATABASE: mautic
      MAUTIC_DB_USER: mautic
      MAUTIC_DB_PASSWORD: ${MAUTIC_DB_PASSWORD}
      DOCKER_MAUTIC_ROLE: mautic_worker
      DOCKER_MAUTIC_WORKERS_CONSUME_EMAIL: "2"
      DOCKER_MAUTIC_WORKERS_CONSUME_HIT: "2"
      DOCKER_MAUTIC_WORKERS_CONSUME_FAILED: "2"
    volumes:
      - mautic-config:/var/www/html/config
      - mautic-logs:/var/www/html/var/logs
      - mautic-media-files:/var/www/html/docroot/media/files
      - mautic-media-images:/var/www/html/docroot/media/images
    depends_on:
      ${NAME}-mautic-db:
        condition: service_healthy

  ${NAME}-mautic-db:
    image: mariadb:10.11
    container_name: "${NAME}-mautic-db"
    restart: unless-stopped
    command: >
      --character-set-server=utf8mb4
      --collation-server=utf8mb4_unicode_ci
    environment:
      MYSQL_DATABASE: mautic
      MYSQL_USER: mautic
      MYSQL_PASSWORD: ${MAUTIC_DB_PASSWORD}
      MYSQL_ROOT_PASSWORD: ${MAUTIC_DB_PASSWORD}
    volumes:
      - mautic-db:/var/lib/mysql
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 10s
      timeout: 5s
      retries: 6

  ${NAME}-postiz:
    image: ghcr.io/gitroomhq/postiz-app:latest
    container_name: "${NAME}-postiz"
    restart: always
    environment:
      MAIN_URL: "http://127.0.0.1:${POSTIZ_PORT}"
      FRONTEND_URL: "http://127.0.0.1:${POSTIZ_PORT}"
      NEXT_PUBLIC_BACKEND_URL: "http://127.0.0.1:${POSTIZ_PORT}/api"
      JWT_SECRET: ${POSTIZ_JWT_SECRET}
      DATABASE_URL: "postgresql://postiz-user:${POSTIZ_DB_PASSWORD}@${NAME}-postiz-db:5432/postiz-db-local"
      REDIS_URL: "redis://${NAME}-postiz-redis:6379"
      BACKEND_INTERNAL_URL: "http://localhost:3000"
      IS_GENERAL: "true"
      DISABLE_REGISTRATION: "false"
      RUN_CRON: "true"
      STORAGE_PROVIDER: "local"
      UPLOAD_DIRECTORY: "/uploads"
      NEXT_PUBLIC_UPLOAD_DIRECTORY: "/uploads"
    ports:
      - "127.0.0.1:${POSTIZ_PORT}:5000"
    depends_on:
      - ${NAME}-postiz-db
      - ${NAME}-postiz-redis

  ${NAME}-postiz-db:
    image: postgres:17-alpine
    container_name: "${NAME}-postiz-db"
    restart: always
    environment:
      POSTGRES_DB: postiz-db-local
      POSTGRES_USER: postiz-user
      POSTGRES_PASSWORD: ${POSTIZ_DB_PASSWORD}
    volumes:
      - postiz-db:/var/lib/postgresql/data

  ${NAME}-postiz-redis:
    image: redis:7-alpine
    container_name: "${NAME}-postiz-redis"
    restart: always
    volumes:
      - postiz-redis:/data

  ${NAME}-activepieces:
    image: ghcr.io/activepieces/activepieces:latest
    container_name: "${NAME}-activepieces"
    restart: unless-stopped
    ports:
      - "127.0.0.1:${AP_PORT}:80"
    environment:
      AP_FRONTEND_URL: "http://127.0.0.1:${AP_PORT}"
      AP_ENGINE_EXECUTABLE_PATH: "dist/packages/engine/main.js"
      AP_DB_TYPE: POSTGRES
      AP_DB_USERNAME: ap_user
      AP_DB_PASSWORD: ${AP_POSTGRES_PASSWORD}
      AP_DB_DATABASE: activepieces
      AP_DB_HOST: ${NAME}-activepieces-db
      AP_DB_PORT: "5432"
      AP_REDIS_HOST: ${NAME}-activepieces-redis
      AP_REDIS_PORT: "6379"
      AP_QUEUE_MODE: REDIS
    volumes:
      - activepieces-cache:/usr/src/app/cache
    depends_on:
      ${NAME}-activepieces-db:
        condition: service_healthy
      ${NAME}-activepieces-redis:
        condition: service_started

  ${NAME}-activepieces-db:
    image: postgres:16-alpine
    container_name: "${NAME}-activepieces-db"
    restart: unless-stopped
    environment:
      POSTGRES_DB: activepieces
      POSTGRES_USER: ap_user
      POSTGRES_PASSWORD: ${AP_POSTGRES_PASSWORD}
    volumes:
      - activepieces-db:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ap_user"]
      interval: 10s
      start_period: 20s

  ${NAME}-activepieces-redis:
    image: redis:7-alpine
    container_name: "${NAME}-activepieces-redis"
    restart: unless-stopped
    volumes:
      - activepieces-redis:/data
${forgejo_services}
volumes:
  mautic-config:
  mautic-logs:
  mautic-media-files:
  mautic-media-images:
  mautic-db:
  postiz-db:
  postiz-redis:
  activepieces-cache:
  activepieces-db:
  activepieces-redis:
${forgejo_volumes}
EOF
}

engine_up() {
  render_compose
  (cd "$DIR" && docker compose up -d 2>&1 | tail -4)
}

status() {
  if [ ! -f "$DIR/docker-compose.yml" ]; then
    printf 'marketing-stack[1]{state,dir}:\n  "not-provisioned","%s"\n' "$DIR"
    return 0
  fi
  (cd "$DIR" && docker compose ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}' 2>/dev/null | head -14)
}

doors() {
  printf 'marketing-stack[1]{service,url}:\n'
  printf '  "Mautic (email automation)",http://127.0.0.1:%s\n' "$MAUTIC_PORT"
  printf '  "Postiz (social publishing)",http://127.0.0.1:%s\n' "$POSTIZ_PORT"
  printf '  "Activepieces (workflow)",http://127.0.0.1:%s\n' "$AP_PORT"
  [ "$WITH_FORGEJO" = 1 ] && printf '  "Forgejo (git · issues · PRs)",http://127.0.0.1:%s\n' "$FORGEJO_PORT"
}

case "$ACTION" in
  up) engine_up ;;
  status) status ;;
  down) [ -f "$DIR/docker-compose.yml" ] && (cd "$DIR" && docker compose down 2>&1 | tail -2) || printf 'marketing-stack: nothing provisioned at %s\n' "$DIR" ;;
  doors) doors ;;
  *) printf 'error: unknown action %s\nhelp: ymir-marketing-stack.sh up|status|down|doors\n' "$ACTION" >&2; exit 2 ;;
esac

# ---- carve the Rune (append-only ledger, in the hoard) -----------------------
# shellcheck source=bin/records/runes-append.sh
. "$ROOT/bin/records/runes-append.sh" 2>/dev/null || true
runes_append "marketing" "stack.$ACTION" --realm "${BROKK_REALM:-}" \
  --message "marketing stack $ACTION (Mautic:$MAUTIC_PORT Postiz:$POSTIZ_PORT Activepieces:$AP_PORT${WITH_FORGEJO:+ Forgejo:$FORGEJO_PORT}) at $DIR" >/dev/null 2>&1 || true