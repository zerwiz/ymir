#!/usr/bin/env bash
# fleet-ensure.sh — the role-gated RAISE (plan 42's fleet services, plan 51's
# role law, and the 2026-09-24 autoboot law — one errand).
#
# The seat rises exactly what its roles owe (heart: the fleet offices;
# forge: the embedding stone; dev: the local web stack + its well door).
# Everything owed joins ONE user target (ymir.target); the install enables
# that target once, and boot pulls the whole set. The raise VERIFIES after it
# acts: a role-owed program that is not enabled or not active is a FAILURE
# with its reason — never a `say ... (warn)` the install steps past.
#
# Usage:
#   fleet-ensure.sh status              # per-role truth (delegates to the proof)
#   fleet-ensure.sh ensure              # materialize + raise + VERIFY (fails loud)
#   fleet-ensure.sh verify              # the proof alone (exit non-zero on gaps)
#   fleet-ensure.sh unit <program>      # materialize ONE unit (the single renderer:
#                                       #   bin/pi/syn-watch.sh start asks it to seat the arm)
#   fleet-ensure.sh doors [--fix]       # the heart's record doors on the tailnet (tailscale serve)
#   fleet-ensure.sh stale [--fix]       # owned units whose ExecStart script moved: STALE / re-render
#   fleet-ensure.sh wire [--check]      # pi's record MCPs on the one road (YMIR_RECORD_ROAD)
#   fleet-ensure.sh --well-url <url>    # the served well URL for this seat's mcp
# Env: BROKK_ROOT_OVERRIDE · BROKK_HOME · YMIR_HOST (role read) · HLIDSKJALF_PORT
#      · HLIDSKJALF_API_PORT · SMIDJA_VIZ_API_PORT · SMIDJA_DB
set -u
# say() first: on macOS a `say` called before its definition is /usr/bin/say, which speaks aloud (2026-11-15).
say() { printf '%s\n' "$*"; }

VERSION="2.0.0"
case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# plan 272, fault 12: a unit this script renders is settled through the register right after it is written
[ -r "$SCRIPT_DIR/../engine/unit-settle-lib.sh" ] && . "$SCRIPT_DIR/../engine/unit-settle-lib.sh"
# Rule 12: never resolve the repo by counting ".." — a door that lives in
# bin/<sub>/ lands on bin/ (which owns no tools/ or apps/). Walk up to the tree
# that owns .pi/ and RULES/ — the repo root — so the template root is the same
# whether this door sits at bin/ or bin/fleet/.
ROOT="${BROKK_ROOT_OVERRIDE:-$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)}"
# app-lib.sh's app_dir prefers YMIR_ROOT_DIR over its own location: a surface
# resolved from bin/desktop/ would otherwise read _apd_root=bin/seat and
# never find apps/. Export the walked root once, here.
export YMIR_ROOT_DIR="$ROOT"
. "$SCRIPT_DIR/../engine/autoboot-lib.sh"
# The operator's home through the ONE resolver (bin/vault/hoard-lib.sh): smidja.service's CMD_DB and
# the operator-home lines below are rendered from it. The autoboot value is the fallback when the lib
# is absent.
HOME_ROOT=""
command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root HOME_ROOT 2>/dev/null
HOME_ROOT="${HOME_ROOT:-$AUTOBOOT_HOME_ROOT}"
DST="$HOME/.fleet"
# The tree that SHIPS the templates may differ from the seat's platform root
# (an updater or installer from a source tree against a packed seat). Normally
# one and the same; the override is how a changed tree raises an existing seat.
#
# BUT A CALLER'S TREE MUST NEVER BE WRITTEN INTO THE OPERATOR'S PERMANENT UNITS.
# 2026-09-24: a smith ran an ensure from its Yggdrasil worktree and this seat's
# ~/.config/systemd/user/nornir.service came out holding
#   ExecStart=/bin/bash <main>/.yggdrasil/<id>/bin/time/nornir-cron-start.sh
# — a DISPOSABLE path. Pruning the worktree would have broken the seat's cron at
# boot, silently. So when no explicit override is given, resolve to the MAIN tree
# through git's common dir (the eindri-watch.sh lesson: a worktree's ensure and
# the main tree's ensure must materialize the same durable paths), and the
# materializer below refuses any unit that still carries a .yggdrasil/ path.
if [ -z "${FLEET_TEMPLATE_ROOT:-}" ]; then
  FLEET_TEMPLATE_ROOT="$ROOT"
  if command -v git >/dev/null 2>&1 && [ -e "$ROOT/.git" ]; then
    _ftr_common="$(git -C "$ROOT" rev-parse --git-common-dir 2>/dev/null)"
    if [ -n "$_ftr_common" ]; then
      _ftr_main="$(cd "$ROOT" && cd "$(dirname "$_ftr_common")" 2>/dev/null && pwd)"
      # Inside a worktree this is the MAIN tree; in the main tree it is itself,
      # and the != keeps it idempotent.
      if [ -n "$_ftr_main" ] && [ "$_ftr_main" != "$ROOT" ] && [ -d "$_ftr_main/tools/mill/systemd" ]; then
        FLEET_TEMPLATE_ROOT="$_ftr_main"
      fi
    fi
    unset _ftr_common _ftr_main
  fi
fi
# RULES/02 §7 — a UNIT MUST NOT EXECUTE FROM A WORKING TREE. The main tree above is
# durable but it is still the directory agents check branches out in, so on any seat
# with a pinned runtime checkout (~/ymir-runtime, moved only by runtime-deploy.sh)
# that checkout — and only it — is a legal target. Measured 2026-11-05: all five user
# units on a second machine executed <main>/bin/... so runtime-pinned-guard refused EVERY
# push from that seat, and no door existed to repin them. This is that door, and it
# says so when it has to fall back.
if [ -z "${YMIR_RUNTIME_PIN_RESOLVED:-}" ]; then
  YMIR_RUNTIME_PIN_RESOLVED=1
  _pin="${YMIR_RUNTIME_DIR:-}"
  if [ -z "$_pin" ]; then
    _cfg="$HOME_ROOT/config/runtime.env"
    [ -r "$_cfg" ] && _pin="$(sed -n 's/^YMIR_RUNTIME_DIR="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$_cfg" | head -1)"
  fi
  # an unexpanded $HOME in the config is resolved here, never guessed later
  case "$_pin" in "\$HOME"/*) _pin="$HOME/${_pin#\$HOME/}" ;; esac
  if [ -n "$_pin" ] && [ -d "$_pin/.git" ] && [ -d "$_pin/tools/mill/systemd" ]; then
    FLEET_TEMPLATE_ROOT="$_pin"
    # printf, not say(): say() is defined further down, and on macOS a bare `say` is /usr/bin/say —
    # it read this line ALOUD on a Mac (2026-11-15). docs/fixes/platforms/2026-11-15-the-bash-floor-on-a-mac.md
    printf '%s\n' "fleet:   units pinned to the runtime checkout $_pin (RULES/02 §7)"
  elif [ -n "$_pin" ]; then
    printf 'fleet: WARNING: the pinned runtime %s is not a usable checkout; the units will execute from %s, which is a WORKING TREE and will be refused by runtime-pinned-guard\n' "$_pin" "$FLEET_TEMPLATE_ROOT" >&2
  fi
  unset _pin _cfg
fi
# A unit that names a disposable tree is a boot failure waiting to happen: refuse
# it loudly rather than seat it.
refuse_disposable_path() {  # <unit-file>
  local u="${1-}" bad
  [ -f "$u" ] || return 0
  bad="$(grep -n '\.yggdrasil/' "$u" 2>/dev/null | head -1)" || true
  if [ -n "$bad" ]; then
    say "fleet: REFUSED — $u names a disposable worktree path:" >&2
    say "fleet:   $bad" >&2
    say "fleet:   remedy: re-run from the MAIN tree, or pass FLEET_TEMPLATE_ROOT=<the durable root>" >&2
    return 1
  fi
  return 0
}
# ── the PINNED RUNTIME (RULES/02 §7) ──────────────────────────────────────────
# A unit that executes the WORKING tree is a machine running whatever branch the
# last agent left checked out. The seat declares its pinned checkout in the home
# ($YMIR_HOME/config/runtime.env → YMIR_RUNTIME_DIR, default ~/ymir-runtime), and
# __YMIR_BIN_DIR__ resolves THERE — so every templated door is rendered against the
# pinned runtime, not against the tree this ensure was run from. Where no pinned
# checkout stands yet, the main tree is named instead (and the ward will say so).
FLEET_BIN_DIR="$FLEET_TEMPLATE_ROOT/bin"
{
  _fr_conf="${AUTOBOOT_HOME_ROOT:+$AUTOBOOT_HOME_ROOT/config/runtime.env}"
  [ -n "$_fr_conf" ] && [ -r "$_fr_conf" ] && . "$_fr_conf"
  _fr_pin="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
  if [ -n "$_fr_pin" ] && [ -d "$_fr_pin/.git" ] && [ -d "$_fr_pin/bin" ]; then
    FLEET_BIN_DIR="$_fr_pin/bin"
  fi
  unset _fr_conf _fr_pin
}
FLEET_TREE_DIR="$(dirname "$FLEET_BIN_DIR")"
WELL_URL="${FLEET_WELL_URL:-http://127.0.0.1:8317/mcp}"
WELL_OVERRIDE=""   # set only by --well-url: force this seat's well door past the gateway
SKILLS_URL="${FLEET_SKILLS_URL:-http://127.0.0.1:8319/mcp}"
SKULD_URL="${FLEET_SKULD_URL:-http://127.0.0.1:8320}"
SNOTRA_URL="${FLEET_SNOTRA_URL:-http://127.0.0.1:8321/mcp}"
GATEWAY_PORT="${MCP_GATEWAY_PORT:-${YMIR_MCP_GATEWAY_PORT:-8316}}"
PORT_BASE="${FLEET_PORT_BASE:-8317}"
CHECK_ONLY=0
EMBED_MISSING=0
MAIL_UNCONFIGURED=0
# the web-stack roots, resolved once per ensure (bin/fleet/fleet-ensure.sh sets them)
APP_DIR=""
VIZ_DIR=""
VIZ_DB=""
ENV_FILE=""
HLIDSKJALF_PORT="${HLIDSKJALF_PORT:-3888}"
HLIDSKJALF_API_PORT="${HLIDSKJALF_API_PORT:-3889}"
SMIDJA_PORT="${SMIDJA_VIZ_API_PORT:-8437}"
GNA_DESK_PORT="${GNA_DESK_PORT:-8494}"

say() { printf '%s\n' "$*"; }

if [ -z "${YMIR_APP_LIB_LOADED:-}" ]; then
  for _fec in "$SCRIPT_DIR/../desktop/app-lib.sh" "$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)/bin/desktop/app-lib.sh"; do
    [ -r "$_fec" ] && { . "$_fec"; YMIR_APP_LIB_LOADED=1; break; }
  done
  unset _fec
fi
if [ -z "${YMIR_SMIDJA_LIB_LOADED:-}" ]; then
  for _fec in "$SCRIPT_DIR/../desktop/smidja-lib.sh" "$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)/bin/desktop/smidja-lib.sh"; do
    [ -r "$_fec" ] && { . "$_fec"; YMIR_SMIDJA_LIB_LOADED=1; break; }
  done
  unset _fec
fi

# Which unit files the templates can materialize (all programs + the target)
PROGRAM_UNIT_SRC() {  # <program> → the template path
  case "${1-}" in
    well-mcp|ratatoskr|mill-worker|cards|skills-mcp|skuld|snotra|snotra-detect|gna-desk|embed|mcp-gateway|door-ward|home-door)
      printf '%s\n' "$FLEET_TEMPLATE_ROOT/tools/mill/systemd/$1.service" ;;
    syn-watch)
      printf '%s\n' "$FLEET_TEMPLATE_ROOT/tools/mill/systemd/ymir-syn-watch.service" ;;
    hlidskjalf-spa|hlidskjalf-gate|mimir|bifrost|smidja|nornir)
      printf '%s\n' "$FLEET_TEMPLATE_ROOT/tools/web/systemd/$1.service" ;;
    ymir.target)
      printf '%s\n' "$FLEET_TEMPLATE_ROOT/tools/web/systemd/ymir.target" ;;
    *) return 1 ;;
  esac
}

# ── the role-gated tool + unit materialization ──────────────────────────────
materialize_tools() {
  # 1) the heart's tools from the repo into the seat's fleet dir (dev seats take
  #    the well door; heart/forge seats the offices) — each copy is best-effort
  #    because the artifacts' ABSENCE is verified loudly AFTER the raise.
  mkdir -p "$DST"
  # Each row is <repo path>:<~/.fleet path>. A DIRECTORY row is copied whole, so
  # the packages/ anchor is preserved and a relative import across packages
  # (e.g. the A2A server's card) resolves in the deployed copy exactly as it
  # does in the repo. Legacy flat rows keep their flat deployed names.
  for pair in "tools/well-mcp/server.ts:well-mcp-server.ts" \
              "packages/a2a/ratatoskr:packages/a2a/ratatoskr" \
              "packages/mcp/skills:packages/mcp/skills" \
              "packages/contracts:packages/contracts" \
              "tools/mill/worker.sh:mill-worker.sh" \
              "tools/tickets-mcp/server.mjs:tickets-mcp-server.mjs" \
              "tools/tickets-mcp/ledger.mjs:ledger.mjs" \
              "tools/tickets-mcp/package.json:package.json" \
              "tools/tickets-mcp/package-lock.json:package-lock.json" \
              "tools/snotra/server.mjs:snotra-server.mjs"; do
    src="${pair%%:*}"; dstn="${pair##*:}"
    [ -e "$ROOT/$src" ] || continue
    mkdir -p "$DST/$(dirname "$dstn")"
    if [ -d "$ROOT/$src" ]; then
      cp -R "$ROOT/$src/." "$DST/$dstn/" 2>/dev/null || true
    else
      cp -f "$ROOT/$src" "$DST/$dstn" 2>/dev/null || true
    fi
  done
  # The Node doors' dependencies (2026-11-12): Skuld and Snotra import the MCP SDK and zod,
  # which nothing declared, so a fresh seat's Skuld died on its first start. The pinned set
  # ships in tools/tickets-mcp/package.json + its lockfile; install it with scripts OFF, and
  # only when the lockfile changed or the SDK is missing.
  if [ -f "$DST/package-lock.json" ] && command -v npm >/dev/null 2>&1; then
    # Every DECLARED dependency must stand, not only the MCP SDK (2026-12-12): Ratatoskr's `@a2a-js/sdk` was
    # missing on the heart while this check, looking at one package, said all was installed.
    _missing=""
    _missing="$(python3 -c 'import json,os,sys
d=sys.argv[1]
for k in json.load(open(os.path.join(d,"package.json"))).get("dependencies",{}):
    if not os.path.isdir(os.path.join(d,"node_modules",k)): print(k)' "$DST" 2>/dev/null | head -1)"
    if [ -n "$_missing" ] || [ ! -d "$DST/node_modules/@modelcontextprotocol/sdk" ] || ! cmp -s "$DST/package-lock.json" "$DST/node_modules/.package-lock.json.deployed" 2>/dev/null; then
      if ( cd "$DST" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund >/dev/null 2>&1 ); then
        cp -f "$DST/package-lock.json" "$DST/node_modules/.package-lock.json.deployed" 2>/dev/null || true
      else
        say "fleet: the Node doors' dependencies did not install — run: cd $DST && npm ci --omit=dev --ignore-scripts" >&2
      fi
    fi
  fi
  # the meeting ear's operator commands — capture, transcribe, ensure — so any
  # seat can run them from ~/.fleet without a repo checkout on its PATH
  # hoard-lib.sh rides along: every one of these commands resolves the
  # operator's home through it, and a seat that has the command without the
  # resolver dies on an unbound YMIR_HOME the moment it runs outside a shell
  # that already knew the home.
  # Each is resolved WHERE IT IS, as a path relative to the tree root — never
  # assumed to be under bin/. Two moves have already taught this: the flat
  # `bin/<name>.sh` paths predated the 2026-09-20 reorganization, and on
  # 2026-10-24 the meeting system left the time shelf entirely for its own
  # (`systems/snotra/`, plan 129). A list that names a path which no longer
  # exists deploys nothing and says nothing, which is how a seat runs an old
  # door for weeks.
  for rel in \
    "systems/snotra/services/ear/snotra-capture.sh" \
    "systems/snotra/services/ear/snotra-transcribe.sh" \
    "systems/snotra/services/ear/snotra-detect.sh" \
    "systems/snotra/services/ear/snotra-iscall.sh" \
    "systems/snotra/services/record/snotra-mine.sh" \
    "systems/snotra/services/ear/snotra-ensure.sh" \
    "systems/snotra/services/ear/snotra-live.sh" \
    "bin/vault/hoard-lib.sh" "bin/records/runes-append.sh" "bin/gates/loud-stop.sh"; do
    f="${rel##*/}"
    [ -f "$ROOT/$rel" ] && cp -f "$ROOT/$rel" "$DST/$f" 2>/dev/null && chmod +x "$DST/$f" 2>/dev/null || true
  done
  # the skills mirror — the master .agents/skills tree, refreshed each ensure
  if [ -d "$ROOT/.agents/skills" ]; then
    rm -rf "$DST/skills" && cp -r "$ROOT/.agents/skills" "$DST/skills" 2>/dev/null || true
  fi
  # the cards root — the seat's own agent card under /.well-known. Its URL is loopback
  # unless the operator names a reachable one (YMIR_FLEET_CARD_URL): a card must not
  # publish the machine's LAN address by default (2026-11-12).
  mkdir -p "$DST/cards-root/.well-known"
  if [ ! -f "$DST/cards-root/.well-known/agent-card.json" ]; then
    cat > "$DST/cards-root/.well-known/agent-card.json" <<CARD
{
  "name": "$(hostname -s 2>/dev/null || echo seat)",
  "description": "Ymir body seat — A2A node (:8301) · cards (:8318)",
  "url": "${YMIR_FLEET_CARD_URL:-http://127.0.0.1:8301}",
  "version": "1.0"
}
CARD
  fi
  [ -f "$DST/cards-root/index.html" ] || printf '<h1>Fleet cards — %s</h1>\n' "$(hostname -s)" > "$DST/cards-root/index.html"
  # the well venv (mcp-proxy only) — materialized HERE, so a seat never inherits
  # the heart's hand-built venv path.
  #
  # mcp-proxy is a stdio<->HTTP adapter and nothing more. It does NOT install the
  # engine: the PyPI project named `engram-mcp` is a DIFFERENT program (a Notion
  # agent with create_page/log_to_notion/send_alert tools) that squats the name
  # the engine's console script also uses. Installing it here made the well door
  # serve the wrong memory to every MCP client (found 2026-11-04). The engine is
  # `engdbram` (import name `engram`) from prereq-ensure, and the unit runs its
  # `engram-mcp` — the harness-integration asset has the full account.
  VENV="$DST/well-venv"
  if [ ! -x "$VENV/bin/mcp-proxy" ]; then
    if command -v python3 >/dev/null 2>&1; then
      python3 -m venv "$VENV" 2>/dev/null && "$VENV/bin/pip" -q install mcp-proxy >/dev/null 2>&1
    fi
  fi
}

# ── the embed gate (A7): the stone is heart/forge-owed; nothing on this seat
# ── writes its unit unless BOTH artifacts exist — so a missing stone FAILS
# ── loudly with the remedy, and a unit that cannot run never loops.

materialize_embed() {
  # The stone rides the fleet's ONE canonical engine — the rail's binary,
  # /usr/local/bin/llama-server, which every heart/forge seat hosts (and whose
  # backends live beside it; a bare copy is a torso without limbs). The unit is
  # written ONLY when both artifacts stand; otherwise the seat fails LOUDLY
  # with the remedy — never a written unit, never a restart loop.
  if [ -x /usr/local/bin/llama-server ] && [ -f "$HOME/Models/embed/nomic-embed-text-v1.5.Q4_K_M.gguf" ]; then
    cp -f "$FLEET_TEMPLATE_ROOT/tools/mill/systemd/embed.service" "$HOME/.config/systemd/user/embed.service"
    refuse_disposable_path "$HOME/.config/systemd/user/embed.service" || return 1
    if command -v unit_settle >/dev/null 2>&1; then unit_settle embed || true; fi
    return 0
  fi
  say "fleet: embed — the embedding stone is owed (heart/forge) but cannot rise:" >&2
  [ -x /usr/local/bin/llama-server ] || say "fleet:   its engine is missing: /usr/local/bin/llama-server (the fleet rail binary)" >&2
  [ -f "$HOME/Models/embed/nomic-embed-text-v1.5.Q4_K_M.gguf" ] || \
    say "fleet:   its model is missing: ~/Models/embed/nomic-embed-text-v1.5.Q4_K_M.gguf" >&2
  say "fleet:   remedy: the rail binary stands on every heart/forge seat; the gguf at ~/Models/embed/ (hf.co/nomic-ai/nomic-embed-text-v1.5)" >&2
  say "fleet:   the unit is NOT written — a stone that cannot run must not restart forever" >&2
  return 1
}

# ── the web stack (A5): dev seats owe the doors as units ────────────────────
web_app_dirs() {  # resolve the app/viz/env/db roots once, into globals
  local _db=""
  # SMIDJA_DB is the operator's pin for the smithy's db: read here, beside the default it overrides.
  [ -n "${SMIDJA_DB:-}" ] && VIZ_DB="$SMIDJA_DB"
  if command -v hoard_local_env >/dev/null 2>&1; then hoard_local_env ENV_FILE 2>/dev/null || true; fi
  ENV_FILE="${ENV_FILE:-$HOME_ROOT/.env.local}"
  if command -v app_dir >/dev/null 2>&1; then app_dir hlidskjalf APP_DIR 2>/dev/null || true; fi
  if command -v smidja_visualizer_dir >/dev/null 2>&1; then smidja_visualizer_dir VIZ_DIR 2>/dev/null || true; fi
  if [ -z "$VIZ_DB" ]; then
    for _db in "$HOME_ROOT/smidja/smidja.db" "$ROOT/apps/smidja/smidja_data/smidja.db"; do
      [ -f "$_db" ] && { VIZ_DB="$_db"; break; }
    done
    VIZ_DB="${VIZ_DB:-$HOME_ROOT/smidja/smidja.db}"
  fi
}

# VIZ_DB may be overridden by the environment (SMIDJA_DB) — web_app_dirs reads it first,
# and the resolved default above wins only when the operator did not pin one.

# ── Gná's desk (plan 193 §14): ARMED ONLY WHERE AN ACCOUNT IS DECLARED ────
# A desk with nothing to read must never be armed: a seat that answers /health with
# no account looks exactly like an empty inbox, and "no mail" would then be a claim
# the machine cannot make — an unconfigured desk must never read as silence. The
# account row is the operator's word, never a default, so the ensure NAMES what is
# missing and arms nothing.
mail_accounts_file() { printf '%s\n' "$HOME_ROOT/hodd/memory/mail/accounts.yaml"; }
mail_accounts_declared() {  # exit 0 iff the scope file carries at least one account row
  local f; f="$(mail_accounts_file)"
  [ -r "$f" ] || return 1
  python3 - "$f" <<'PY' 2>/dev/null
import sys, yaml
try:
    rows = (yaml.safe_load(open(sys.argv[1])) or {}).get("accounts") or []
except Exception:
    raise SystemExit(1)
raise SystemExit(0 if any(isinstance(r, dict) and r.get("id") for r in rows) else 1)
PY
}

materialize_web_unit() {  # <program> — substitute the per-seat roots into the template
  local p="$1" template dst tmp
  template="$(PROGRAM_UNIT_SRC "$p")"
  dst="$HOME/.config/systemd/user/$(autoboot_unit_of "$p")"
  # Render BESIDE the unit and refuse there, then seat it: a refused render must leave
  # the PREVIOUS unit standing. Measured 2026-11-05 — an ensure run from a Yggdrasil
  # worktree wrote the worktree's app dirs into three live units and only then refused
  # them, leaving the seat pointed at a disposable path it had just called unlawful.
  tmp="$dst.render.$$"
  sed -e "s|__YMIR_APP_DIR__|$APP_DIR|g" \
      -e "s|__YMIR_VIZ_DIR__|$VIZ_DIR|g" \
      -e "s|__YMIR_VIZ_DB__|$VIZ_DB|g" \
      -e "s|__YMIR_ENV_FILE__|$ENV_FILE|g" \
      -e "s|__YMIR_BIN_DIR__|$FLEET_BIN_DIR|g" \
      -e "s|__YMIR_TREE__|$FLEET_TREE_DIR|g" \
      -e "s|__YMIR_OPERATOR_HOME__|$HOME_ROOT|g" \
      -e "s|__YMIR_GNA_DESK_PORT__|$GNA_DESK_PORT|g" \
      -e "s|__YMIR_OPERATOR_STATE__|$HOME_ROOT/state|g" \
      -e "s|__YMIR_OPERATOR_CONFIG__|$HOME_ROOT/config|g" \
      -e "s|__YMIR_HLIDSKJALF_PORT__|$HLIDSKJALF_PORT|g" \
      -e "s|__YMIR_HLIDSKJALF_API_PORT__|$HLIDSKJALF_API_PORT|g" \
      -e "s|__YMIR_SMIDJA_PORT__|$SMIDJA_PORT|g" \
      "$template" > "$tmp" || { rm -f "$tmp"; return 1; }
  refuse_disposable_path "$tmp" || { rm -f "$tmp"; return 1; }
  mv -f "$tmp" "$dst"
  if command -v unit_settle >/dev/null 2>&1; then unit_settle "$(basename "$dst" .service)" || true; fi
}

materialize_units() {  # <owed...> — every owed unit + the target; purge the stale
  local owed="$1" p="" i=0
  # the ONE target, every seat
  cp -f "$FLEET_TEMPLATE_ROOT/tools/web/systemd/ymir.target" "$HOME/.config/systemd/user/ymir.target"
  refuse_disposable_path "$HOME/.config/systemd/user/ymir.target" || return 1
  mkdir -p "$HOME/.config/systemd/user"
  for p in $owed; do
    case "$p" in
      embed)
        case " $AUTOBOOT_HOST_ROLES " in *heart*|*forge*) ;;
          *) say "fleet: embed not owed here (roles: $AUTOBOOT_HOST_ROLES)" ;; esac
        materialize_embed || EMBED_MISSING=1
        ;;
      a2abridge-directory)
        # The mesh directory is an ENGINE-OWNED unit: a2abridge's own installer
        # writes and enables a2abridge-directory.service, so there is no Ymir
        # template to copy. Absent here = the engine was never seated; name the
        # remedy loudly rather than writing a unit the engine would own.
        if [ ! -f "$HOME/.config/systemd/user/a2abridge-directory.service" ]; then
          say "fleet: a2abridge-directory — the mesh engine's unit is missing" >&2
          say "fleet:   remedy: bin/bridge/a2abridge-ensure.sh ensure --install (bin/engine/ymir-install.sh step does this)" >&2
          A2A_MISSING=1
        fi
        ;;
      # the templated units: their ExecStart carries the DURABLE roots
      # (__YMIR_BIN_DIR__ = the pinned runtime, never a disposable worktree), which
      # is what the watch needs to reach the doors it calls.
      hlidskjalf-spa|hlidskjalf-gate|mimir|bifrost|smidja|nornir|mcp-gateway|door-ward|home-door|syn-watch|snotra-detect|gna-desk|well-mcp)
        case "$p" in
          gna-desk)
            if mail_accounts_declared; then materialize_web_unit "$p"
            else say "fleet: gna-desk — NOT ARMED: $(mail_accounts_file) holds no account row" >&2; fi ;;
          *)
            materialize_web_unit "$p" ;;
        esac
        ;;
      *)  # the mill/offices — %h-native templates, copied as they ship
        if [ -f "$(PROGRAM_UNIT_SRC "$p")" ]; then
          cp -f "$(PROGRAM_UNIT_SRC "$p")" "$HOME/.config/systemd/user/$(autoboot_unit_of "$p")"
          refuse_disposable_path "$HOME/.config/systemd/user/$(autoboot_unit_of "$p")" || return 1
        else
          say "fleet: $p — no unit template (tools/mill/systemd/$p.service missing)" >&2
          EMBED_MISSING=1  # any missing template is a loud gap, not a skip
        fi
        ;;
    esac
  done
}

purge_stale_units() {  # <owed...> — units NOT owed must not stand (a stale unit
  # is how the old lie survived: enabled by an earlier hand, looping forever).
  # ymir.target is OWED BY EVERY SEAT — never a purge candidate.
  local owed="$1" p=""
  for p in $AUTOBOOT_PROGRAMS; do
    case " $owed " in *" $p "*) continue ;; esac
    if [ -f "$HOME/.config/systemd/user/$(autoboot_unit_of "$p")" ] || \
       systemctl --user is-enabled --quiet "$(autoboot_unit_of "$p")" 2>/dev/null || \
       [ -e "$HOME/.config/systemd/user/ymir.target.wants/$(autoboot_unit_of "$p")" ] || \
       [ -e "$HOME/.config/systemd/user/default.target.wants/$(autoboot_unit_of "$p")" ]; then
      systemctl --user stop "$(autoboot_unit_of "$p")" 2>/dev/null || true
      systemctl --user disable "$(autoboot_unit_of "$p")" 2>/dev/null || true
      rm -f "$HOME/.config/systemd/user/$(autoboot_unit_of "$p")" "$HOME/.config/systemd/user/"*.target.wants/"$(autoboot_unit_of "$p")" 2>/dev/null || true
      systemctl --user reset-failed "$(autoboot_unit_of "$p")" 2>/dev/null || true
      say "fleet: purged stale unit $(autoboot_unit_of "$p") (not owed by roles: $AUTOBOOT_HOST_ROLES)"
    fi
  done
}

# ── linger (A4): a headless seat's boot needs it, or nothing rises ──────────
linger_assert() {  # exit 0 on ok; prints the value and the remedy when it fails
  local v
  v="$(autoboot_linger)"
  say "fleet: Linger=$v (loginctl show-user $USER -p Linger)"
  if [ "$v" = "yes" ]; then return 0; fi
  if ! autoboot_is_headless; then
    say "fleet: display seat — units rise with the login session; linger left as-is"
    return 0
  fi
  if loginctl enable-linger "$USER" 2>/dev/null; then
    v="$(autoboot_linger)"
    say "fleet: Linger enabled -> $v"
    [ "$v" = "yes" ] && return 0
  fi
  say "fleet: FAIL — Linger=no on a headless seat means NOTHING rises at boot" >&2
  say "fleet:   remedy: sudo loginctl enable-linger $USER   (run by the seat's admin)" >&2
  return 1
}

# ── retire the manual stack (A5) ─────────────────────────────────────────────
# The web stack used to be "run scripts/start.sh and hope" — pid-file daemons
# nothing at boot called. The units now own those ports, so the old daemons
# must retire or the unit's first start collides with a process the platform
# no longer supervises. The pid files and the bridge scripts know their own;
# the raise only takes over what the unit set is about to own.
retire_manual_stack() {
  # A pid file names the daemon it launched — but start.sh's wrappers fork
  # children (npm → vite, bun) that hold the port after the parent dies, so a
  # pid-file kill leaves a ghost on the very port the unit must bind. Kill by
  # PORT: what listens is what the unit will fight.
  retire_port() {  # <port>
    local port="$1" pid=""
    pid="$(ss -tlnpH 2>/dev/null | awk -v p=":$port" '$4 ~ p { gsub(/.*pid=/,"",$6); gsub(/,.*/,"",$6); print $6; exit }')"
    [ -n "$pid" ] || pid="$(lsof -ti tcp:"$port" 2>/dev/null | head -1 || true)"
    case "$pid" in
      ''|*[!0-9]*) return 0 ;;
    esac
    kill "$pid" 2>/dev/null && say "fleet: retired the listener on :$port (pid $pid)" || true
    wait 2>/dev/null || true
  }
  retire_port "${HLIDSKJALF_PORT:-3888}"
  retire_port "${HLIDSKJALF_API_PORT:-3889}"
  retire_port "${SMIDJA_VIZ_API_PORT:-8437}"
  local f
  for f in "$ROOT/.run/hlidskjalf.pid" "$ROOT/.run/hlidskjalf-api.pid" "$ROOT/.run/smidja-viz-api.pid"; do
    rm -f "$f"
  done
  if [ -x "$ROOT/bin/bridge/mimir-bridge.sh" ]; then
    "$ROOT/bin/bridge/mimir-bridge.sh" --stop >/dev/null 2>&1 && say "fleet: retired the manual well bridge" || true
  fi
  if [ -x "$ROOT/bin/bridge/bifrost-bridge.sh" ]; then
    "$ROOT/bin/bridge/bifrost-bridge.sh" --stop >/dev/null 2>&1 && say "fleet: retired the manual model bridge" || true
  fi
}

# ── the raise: enable THE target, enable+start every owed unit, then VERIFY ──
raise_units() {  # <owed...>
  local owed="$1" p="" fail=0
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  if systemctl --user enable ymir.target >/dev/null 2>&1; then
    say "fleet: ymir.target enabled (the one object boot pulls)"
  else
    say "fleet: FAIL — could not enable ymir.target" >&2; fail=1
  fi
  for p in $owed; do
    case "$p" in
      embed) [ "${EMBED_MISSING:-0}" = 1 ] && continue ;;
      a2abridge-directory) [ "${A2A_MISSING:-0}" = 1 ] && continue ;;
      gna-desk) mail_accounts_declared || continue ;;
    esac
    if systemctl --user enable --now "$(autoboot_unit_of "$p")" >/dev/null 2>&1; then
      say "fleet: $(autoboot_unit_of "$p") enabled + started"
    else
      say "fleet: FAIL — could not raise $(autoboot_unit_of "$p") (systemctl --user enable --now $(autoboot_unit_of "$p"))" >&2
      fail=1
    fi
  done
  # Nornir is a oneshot with RemainAfterExit: the unit stays `active (exited)` after
  # its scheduler loop retires (the loop lives only while a session lock holds), so
  # `enable --now` is a no-op and a session that opens later finds the unit green and
  # the schedule dead — autoboot verify then reads "enabled but not active". A live
  # session with no live loop is the one case a restart is owed.
  case " $owed " in *" nornir "*)
    if autoboot_is_unit_active nornir && ! autoboot_cron_up && autoboot_cron_alive_owner; then
      if systemctl --user restart "$(autoboot_unit_of nornir)" >/dev/null 2>&1; then
        say "fleet: $(autoboot_unit_of nornir) restarted (a session is live, its scheduler loop was not)"
      else
        say "fleet: FAIL — could not restart $(autoboot_unit_of nornir)" >&2; fail=1
      fi
    fi ;;
  esac
  return "$fail"
}

# ── the whole truth, after the raise ────────────────────────────────────────
raise_verify() {  # <owed...>
  # A verify raced against the first boot reads "activating"/"inactive" for a
  # unit that IS rising — a race the platform calls a lie worth removing. Wait
  # for the just-started units to settle (bounded), then prove them.
  local owed="$1" p="" settle=$((SECONDS+30))
  while [ "$SECONDS" -lt "$settle" ]; do
    local settled=1
    for p in $owed; do
      autoboot_is_unit_active "$p" || { settled=0; break; }
    done
    [ "$settled" = 1 ] && break
    sleep 1
  done
  local ver
  if [ -x "$SCRIPT_DIR/../engine/ymir-autoboot.sh" ]; then
    "$SCRIPT_DIR/../engine/ymir-autoboot.sh" verify --quiet
    ver=$?
  else
    ver=1
  fi
  if [ "$ver" = 0 ]; then
    say "fleet: verified — every role-owed program is enabled and standing"
  else
    say "fleet: FAIL — a role-owed program is not rising; the rows above name them" >&2
  fi
  return "$ver"
}

# ── where the heart's doors listen (ticket ymir/80, plan 194) ───────────────────
# The record doors ask for no credential, so they listen on LOOPBACK and nowhere else. The fleet
# reaches them over the tailnet through the token ward (bin/ward/door_ward.py), which `tailscale
# serve` publishes (heart_doors below). Until plan 194 this function wrote the heart's tailnet
# address into YMIR_FLEET_BIND, which put every record door on the tailnet with no token.
# Ratatoskr (the A2A node) is not a record door and keeps its tailnet listener, by its own knob.
# A block this script wrote itself is retired; a line the operator wrote is named, never edited.
heart_bind() {
  case " $AUTOBOOT_HOST_ROLES " in *" heart "*) ;; *) return 0 ;; esac
  local envf="$HOME/.config/ymir/fleet.env" tail
  if [ -f "$envf" ] && grep -q '^# written by bin/fleet/fleet-ensure.sh (ticket ymir/80)' "$envf"; then
    cp -p "$envf" "$envf.bak-plan194"
    awk '/^# written by bin\/fleet\/fleet-ensure.sh \(ticket ymir\/80\)/ {ours=1; next}
         ours && /^# Loopback for its own clients/ {next}
         ours && /^YMIR_FLEET_BIND(_SHARED)?=/ {next}
         {ours=0; print}' "$envf.bak-plan194" > "$envf"
    say "fleet: retired the tailnet bind this script wrote into $envf (kept: $envf.bak-plan194) — restart the record doors"
  fi
  if [ -f "$envf" ] && grep -E '^YMIR_FLEET_BIND(_SHARED)?=' "$envf" | grep -vqE "^[A-Z_]+=[\"']?(127\.0\.0\.1)?[\"']?$"; then
    say "fleet: WARNING: $envf widens the record doors past loopback, where they ask for no token (plan 194)" >&2
    say "fleet:   remedy: remove the YMIR_FLEET_BIND lines and restart the doors; the tailnet comes through the ward" >&2
  fi
  [ -f "$envf" ] && grep -qE '^RATATOSKR_HOST=' "$envf" && return 0
  tail="$(python3 - "$AUTOBOOT_FLEET_REGISTRY" "$AUTOBOOT_HOST" <<'PY' 2>/dev/null
import json, sys
try: doc = json.load(open(sys.argv[1]))
except Exception: sys.exit(0)
hosts = doc.get("hosts") or {}
me = hosts.get(sys.argv[2]) or hosts.get(doc.get("heart") or "") or {}
if len(hosts) > 1:
    name = (me.get("tailnet") or "").split("://")[-1].split(":")[0].split("/")[0]
    if name:
        # a listener needs an address, not a name that only resolves once MagicDNS is up
        import socket
        try: print(socket.gethostbyname(name))
        except OSError: print(name)
PY
)"
  [ -n "$tail" ] || return 0
  mkdir -p "$(dirname "$envf")"
  printf '# Ratatoskr only: loopback and the tailnet. The record doors stay on loopback (plan 194).\nRATATOSKR_HOST="127.0.0.1 %s"\n' "$tail" >>"$envf"
  say "fleet: Ratatoskr listens on loopback + $tail (tailnet); the record doors stay on loopback — written to $envf"
}

# ── the seat's pi mcp-adapter.json wiring (the doors the harness drinks from) ──────
wire_mcp() {  # the record MCPs, on the ONE road record_wiring resolves (plan 405, F7)
  # The gateway road needs the ssh road to the heart's doors (bin/bridge/heart-doors.sh, one ssh
  # forward the gateway tries first); the heart road reaches the doors the heart publishes on the
  # tailnet (heart_doors, step 1) and needs no forward.
  mkdir -p "$HOME/.pi/agent"
  case " $AUTOBOOT_HOST_ROLES " in
    *" heart "*) ;;
    *) if [ "$(record_wiring road 2>/dev/null | tail -1)" = gateway ]; then
         if [ "$CHECK_ONLY" = 1 ]; then
           "$FLEET_BIN_DIR/bridge/heart-doors.sh" status >/dev/null 2>&1 \
             || say "fleet: heart-doors — the ssh road to the heart's doors is down (bin/bridge/heart-doors.sh ensure)" >&2
         else
           "$FLEET_BIN_DIR/bridge/heart-doors.sh" ensure >/dev/null 2>&1 \
             || say "fleet: heart-doors — could not raise the ssh road to the heart (bin/bridge/heart-doors.sh status)" >&2
         fi
       fi ;;
  esac
  record_wiring write
}

# ── the record doors' wiring: ONE road, checked and written by one resolver (plan 405, F7) ──
# Measured 2026-12-10: one seat's snotra pointed straight at the heart while another went through its
# gateway — two roads, neither written down. The Allfather's word that day (through the counsellor): a seat's pi
# points its record MCPs straight at the HEART'S TAILNET DOORS (which step 1 publishes), so every
# seat uses the heart and nothing clashes. So the road is one knob, YMIR_RECORD_ROAD:
#   heart    http://<the heart's tailnet address, from the fleet registry>:<port>/mcp, with a token
#            REFERENCE (plan 194): `Authorization: !<runtime>/bin/ward/door-token.sh header`, which
#            reads this seat's token from the vault when pi connects. The value is never in the file.
#            On the heart itself the same doors are 127.0.0.1 and ask for no token.
#            a2abridge sends no header, so its A2A_DIRECTORY points at this seat's own forward.
#   gateway  http://127.0.0.1:<this seat's gateway>/mcp/<door> (cache + journal when the heart is dark)
#   auto     (the default) heart, whenever the registry names the heart's tailnet address — the heart
#            included (the council's word, plan 405 §A: ONE road to the record for every seat); else
#            gateway. The config is GENERATED from the registry, never written by hand. On the heart road a
#            write fails when the heart is dark (no journal queues it): a seat reads its local copy, never
#            writes past the heart.
# Both of pi's files (mcp-adapter.json and pi's own mcp.json) carry the same four doors; anything
# else the operator seated there is kept. --well-url and FLEET_SNOTRA_URL still override one door.
RECORD_DOORS="well bolthorn skuld snotra"
RECORD_ROAD="${YMIR_RECORD_ROAD:-auto}"
record_wiring() {  # check|write|road — exit 1 on drift (check); `road` prints the road alone
  python3 -c '
import json, os, sys
(mode, gp, well_override, snotra_override, home, doors, road, reg, me,
 wp, sp, tp, np_, bindir, fwd) = sys.argv[1:16]
try: doc = json.load(open(reg))
except Exception: doc = {}
hosts = doc.get("hosts") or {}
heart = str(doc.get("heart") or "")
mine = (hosts.get(me) or {}).get("roles") or []
addr = ((hosts.get(heart) or {}).get("tailnet") or "").split("://")[-1].split(":")[0].split("/")[0]
if road == "auto":
    road = "heart" if addr else "gateway"
if road == "heart" and not addr:
    print("fleet: YMIR_RECORD_ROAD=heart, but the registry names no tailnet address for the heart — using the gateway")
    road = "gateway"
if road not in ("heart", "gateway"):
    print("fleet: unknown YMIR_RECORD_ROAD=%s (heart|gateway|auto)" % road); sys.exit(2)
if mode == "road":
    print(road); sys.exit(0)
ports = {"well": wp, "bolthorn": sp, "skuld": tp, "snotra": np_}
on_heart = "heart" in mine
token_ref = {"Authorization": "!\"%s/ward/door-token.sh\" header" % bindir}
if road == "heart":
    host = "127.0.0.1" if on_heart else addr
    want = {d: "http://%s:%s/mcp" % (host, ports[d]) for d in doors.split()}
else:
    want = {d: "http://127.0.0.1:%s/mcp/%s" % (gp, d) for d in doors.split()}
if well_override: want["well"] = well_override
if snotra_override: want["snotra"] = snotra_override
rows = []
for name in ("mcp-adapter.json", "mcp.json"):
    p = os.path.join(home, ".pi/agent", name)
    if mode == "check" and not os.path.exists(p):
        continue
    try: d = json.load(open(p)) or {}
    except Exception: d = {}
    servers = d.setdefault("mcpServers", {})
    for door, url in want.items():
        cur = servers.get(door)
        got = cur.get("url", "") if isinstance(cur, dict) else ""
        entry = {"url": url}
        if road == "heart" and not on_heart and url.startswith("http://%s:" % addr):
            entry["headers"] = token_ref
        held = (cur.get("headers") if isinstance(cur, dict) else None) or None
        if got != url or held != entry.get("headers"):
            rows.append((name, door, got or "absent", url + (" +token reference" if "headers" in entry else "")))
            if mode == "write":
                servers[door] = entry
    bridge = servers.get("a2abridge")
    if road == "heart" and not on_heart and isinstance(bridge, dict):
        local = "http://127.0.0.1:%s" % fwd
        now = (bridge.get("env") or {}).get("A2A_DIRECTORY", "")
        if now != local:
            rows.append((name, "a2abridge", now or "default", local))
            if mode == "write":
                bridge.setdefault("env", {})["A2A_DIRECTORY"] = local
    if mode == "write":
        os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump(d, open(p, "w"), indent=2)
if mode == "write":
    print("fleet: record doors wired by the %s road (%d entr%s changed)" % (road, len(rows), "y" if len(rows) == 1 else "ies"))
    sys.exit(0)
if rows:
    print("record_doors[%d]{file,door,now,want}:" % len(rows))
    for r in rows: print("  \"%s\",\"%s\",\"%s\",\"%s\"" % r)
    print("fleet: a record door is off the %s road — mend: bin/fleet/fleet-ensure.sh wire" % road)
    sys.exit(1)
print("record_doors: every record door is on the %s road" % road)
' "$1" "$GATEWAY_PORT" "$WELL_OVERRIDE" "${FLEET_SNOTRA_URL:-}" "$HOME" "$RECORD_DOORS" "$RECORD_ROAD" \
    "$AUTOBOOT_FLEET_REGISTRY" "$AUTOBOOT_HOST" "${YMIR_MCP_WELL_PORT:-8317}" "${YMIR_MCP_SKILLS_PORT:-8319}" \
    "${YMIR_MCP_TICKETS_PORT:-8320}" "${YMIR_MCP_SNOTRA_PORT:-8321}" "$FLEET_BIN_DIR" "${YMIR_DOOR_FORWARD_PORT:-17777}"
}
wire_check() { record_wiring check; }

# ── the heart's doors on the tailnet (plan 405, F3 · plan 194) ──────────────────────
# The heart's record doors bind loopback (2026-11-12). On a HEART, `tailscale serve` publishes on the
# tailnet the TOKEN WARD in front of each door (bin/ward/door_ward.py, <port> + 20000), never the door
# itself, never funnel and never a wide bind. Nothing is published unless its ward answers 401 to a
# tokenless request, and a serve that still points at a bare door is OPEN: `--fix` moves it behind the
# ward, or takes it down when the ward is not standing. Ports come from the knobs the gateway reads
# (RULES/07). YMIR_HEART_TAILNET_SERVE=0 publishes nothing; the list is YMIR_HEART_TAILNET_DOORS.
TAILSCALE_BIN="${YMIR_TAILSCALE_BIN:-tailscale}"
DOOR_WARD="${YMIR_DOOR_WARD_BIN:-$SCRIPT_DIR/../ward/door_ward.py}"
heart_tailnet_ports() {
  if [ -n "${YMIR_HEART_TAILNET_DOORS:-}" ]; then printf '%s\n' "$YMIR_HEART_TAILNET_DOORS"; return; fi
  python3 "$DOOR_WARD" ports | awk '{printf "%s ", $1}'
}
ward_stands() {  # <ward port> [tries] — exit 0 iff it refuses a tokenless request
  local i
  for i in $(seq 1 "${2:-1}"); do
    python3 "$DOOR_WARD" check "$1" >/dev/null 2>&1 && return 0
    [ "$i" = "${2:-1}" ] || sleep 1
  done
  return 1
}
heart_doors() {  # [--fix] — status rows; --fix serves what is absent. exit 1 on a gap in status.
  local fix="${1:-}" p w ports served now rc=0 n=0 out
  case " $AUTOBOOT_HOST_ROLES " in *" heart "*) ;; *)
    say "fleet: heart doors — skip: this seat is not the heart (roles: $AUTOBOOT_HOST_ROLES)"; return 0 ;; esac
  if [ "${YMIR_HEART_TAILNET_SERVE:-1}" = 0 ]; then
    say "fleet: heart doors — skip: YMIR_HEART_TAILNET_SERVE=0 (the seats reach the doors by bin/bridge/heart-doors.sh)"; return 0
  fi
  if ! command -v "$TAILSCALE_BIN" >/dev/null 2>&1; then
    say "fleet: heart doors — skip: tailscale is absent here, so the doors stay on loopback"
    say "fleet:   remedy: install tailscale and join the tailnet, or reach the doors by bin/bridge/heart-doors.sh"
    return 0
  fi
  served="$("$TAILSCALE_BIN" serve status --json 2>/dev/null | python3 -c '
import json, sys
try: d = json.load(sys.stdin) or {}
except Exception: d = {}
print(" ".join("%s=%s" % (p, (v or {}).get("TCPForward", "") or "web") for p, v in (d.get("TCP") or {}).items()))' 2>/dev/null)"
  ports="$(heart_tailnet_ports)"
  for p in $ports; do n=$((n+1)); done
  printf 'heart_tailnet_doors[%s]{port,state}:\n' "$n"
  for p in $ports; do
    w=$((p + ${YMIR_DOOR_WARD_OFFSET:-20000}))
    case " $served " in
      *" $p=127.0.0.1:$w "*) now=warded ;;
      *" $p="*) now=OPEN ;;
      *) now=absent ;;
    esac
    if [ "$now" = warded ]; then
      if ward_stands "$w"; then printf '  "%s","served"\n' "$p"
      else printf '  "%s","served, ward down"\n' "$p"; rc=1; fi
      continue
    fi
    if [ "$fix" != --fix ]; then
      printf '  "%s","%s"\n' "$p" "$now"; rc=1; continue
    fi
    # an open serve is taken down first, whatever happens next
    if [ "$now" = OPEN ] && ! out="$("$TAILSCALE_BIN" serve --tcp="$p" off 2>&1)"; then
      printf '  "%s","OPEN"\n' "$p"
      say "fleet: heart doors — could not take down the open serve on :$p: $out" >&2; rc=1; continue
    fi
    if ! ward_stands "$w" 5; then
      printf '  "%s","closed: ward down"\n' "$p"; rc=1; continue
    fi
    if out="$("$TAILSCALE_BIN" serve --bg --tcp "$p" "tcp://127.0.0.1:$w" 2>&1)"; then
      printf '  "%s","served"\n' "$p"
    else
      printf '  "%s","skipped"\n' "$p"
      case "$out" in *[Aa]ccess\ denied*|*denied*|*permission*|*operator*)
        say "fleet: heart doors — skip: tailscale refused this user ($out)"
        say "fleet:   remedy: sudo tailscale set --operator=$USER   (once, by the seat's admin), then: bin/fleet/fleet-ensure.sh doors --fix"
        return 0 ;;
      esac
      say "fleet: heart doors — tailscale serve :$p failed: $out" >&2; rc=1
    fi
  done
  [ "$rc" = 0 ] || say "fleet: a heart door is not served behind its ward — mend: systemctl --user restart door-ward && bin/fleet/fleet-ensure.sh doors --fix"
  return "$rc"
}

# ── a unit whose script moved (plan 405, F1) ────────────────────────────────────────
# Measured 2026-12-10: mcp-gateway.service still ran bin/mcp-gateway.sh after the script moved to
# bin/bridge/, and restarted 2881 times with status 127. Every owned unit's ExecStart is read; a
# script path in it that no longer exists makes the unit STALE. `stale --fix` (and `ensure`)
# re-renders it from its template, resets the failure and restarts it.
unit_missing_paths() {  # <unit-file> -> each absolute ExecStart path that does not exist
  local u="$1" line w
  while IFS= read -r line; do
    line="${line#ExecStart=}"; line="${line//%h/$HOME}"
    for w in $line; do
      w="${w#[-@+!:]}"
      case "$w" in /*) [ -e "$w" ] || printf '%s\n' "$w" ;; esac
    done
  done < <(grep -E '^ExecStart=' "$u" 2>/dev/null)
}
stale_units() {  # [--fix] — exit 1 on a stale unit left standing
  local fix="${1:-}" p u miss rc=0 n=0 rows="" owed=""
  autoboot_owed owed
  for p in $AUTOBOOT_PROGRAMS; do
    u="$HOME/.config/systemd/user/$(autoboot_unit_of "$p")"
    [ -f "$u" ] || continue
    miss="$(unit_missing_paths "$u" | head -1)"
    [ -n "$miss" ] || continue
    if [ "$fix" = --fix ] && case " $owed " in *" $p "*) true ;; *) false ;; esac; then
      materialize_units "$p" >/dev/null 2>&1 || true
      systemctl --user daemon-reload >/dev/null 2>&1 || true
      systemctl --user reset-failed "$(autoboot_unit_of "$p")" >/dev/null 2>&1 || true
      systemctl --user restart "$(autoboot_unit_of "$p")" >/dev/null 2>&1 || true
      if [ -z "$(unit_missing_paths "$u" | head -1)" ]; then
        rows="$rows  \"$p\",\"re-rendered\",\"$miss\"\n"; n=$((n+1)); continue
      fi
    fi
    rows="$rows  \"$p\",\"STALE\",\"$miss\"\n"; n=$((n+1)); rc=1
  done
  if [ "$n" = 0 ]; then say "stale_units: none — every owned unit's ExecStart names a script that exists"; return 0; fi
  printf 'stale_units[%s]{program,state,missing}:\n' "$n"; printf '%b' "$rows"
  [ "$rc" = 0 ] || say "fleet: a unit names a script that moved — mend: bin/fleet/fleet-ensure.sh stale --fix (a unit no role owes is purged by ensure)"
  return "$rc"
}

status() {
  local rc=0
  if [ -x "$SCRIPT_DIR/../engine/ymir-autoboot.sh" ]; then
    "$SCRIPT_DIR/../engine/ymir-autoboot.sh" status || rc=1
  else
    say "error: no ymir-autoboot.sh — the proof is missing" >&2
    return 1
  fi
  autoboot_owed_roles AUTOBOOT_HOST_ROLES
  stale_units || rc=1
  heart_doors || rc=1
  wire_check || rc=1
  return "$rc"
}

# A seat that writes through the home door keeps its backup fresh on a timer (plan 126).
raise_home_backup() {
  [ "$(python3 "$SCRIPT_DIR/../vault/home_door.py" mode 2>/dev/null)" = seat ] || return 0
  bash "$SCRIPT_DIR/../vault/home-sync-clock.sh" --install-timer \
    || say "fleet: home backup — NOT ARMED: the timer was not installed (bin/vault/home-sync-clock.sh --install-timer)"
}

# The canary (plan 392) stands on every seat that does work: its toolchain, its unit, running.
# A failure is said and is not fatal — a seat without its checker still serves.
raise_canary() {
  case " $AUTOBOOT_HOST_ROLES " in *" heart "*|*" forge "*|*" dev "*) ;; *) return 0 ;; esac
  python3 -I "$SCRIPT_DIR/../engine/elixir_ensure.py" ensure \
    || { say "fleet: canary — NOT ARMED: no Elixir (bin/engine/prereq-ensure.sh elixir)"; return 0; }
  # the canary lives in the plane now (zerwiz/ymir-plane apps/canary); a seat without the plane installs it first
  python3 -I "$SCRIPT_DIR/../canary/canary.py" where >/dev/null 2>&1 \
    || bash "$SCRIPT_DIR/../apps/apps.sh" install ymir-plane >/dev/null 2>&1 \
    || { say "fleet: canary — NOT ARMED: the plane is not installed (bin/apps/apps.sh install ymir-plane)"; return 0; }
  { bash "$SCRIPT_DIR/../engine/units.sh" write ymir-canary \
      && systemctl --user enable --now ymir-canary.service; } \
    || say "fleet: canary — NOT ARMED: the unit did not start (systemctl --user status ymir-canary)"
}

# The registry (plan 312) stands on the heart: the timer writes the index, the service answers from it.
raise_registry() {
  case " $AUTOBOOT_HOST_ROLES " in *" heart "*) ;; *) return 0 ;; esac
  { bash "$SCRIPT_DIR/../engine/units.sh" write registry-write \
      && bash "$SCRIPT_DIR/../engine/units.sh" write ymir-registry \
      && systemctl --user enable --now registry-write.timer ymir-registry.service; } \
    || say "fleet: registry — NOT ARMED: a unit did not start (systemctl --user status ymir-registry registry-write.timer)"
}

# The seat lock stands on every seat that hosts a helm, written from the register (config/units.yaml).
# A transient unit of the same name (systemd-run) shadows the written file, so it is stopped first.
raise_seat_lock() {
  case " $AUTOBOOT_HOST_ROLES " in *" heart "*|*" forge "*|*" dev "*) ;; *) return 0 ;; esac
  if [ "$(systemctl --user show -p Transient --value ymir-seat-lock.service 2>/dev/null)" = yes ]; then
    systemctl --user stop ymir-seat-lock.service \
      && say "fleet: seat lock — the transient unit is stopped; the written one takes its place"
  fi
  { bash "$SCRIPT_DIR/../engine/units.sh" write ymir-seat-lock \
      && systemctl --user daemon-reload \
      && systemctl --user enable --now ymir-seat-lock.service; } \
    || say "fleet: seat lock — NOT HELD: the unit did not start (systemctl --user status ymir-seat-lock)"
}

ensure() {
  local owed="" roles="" _p="" _keep=""
  EMBED_MISSING=0
  A2A_MISSING=0
  MAIL_UNCONFIGURED=0
  autoboot_owed_roles AUTOBOOT_HOST_ROLES
  autoboot_owed owed
  # Gná's desk is owed only where an ACCOUNT IS DECLARED (plan 193 §14). A seat with
  # no account row is not owed a desk: raise it and the silence looks like an empty
  # inbox. Name what is missing, arm nothing, and let the two other roles carry on.
  if ! mail_accounts_declared; then
    case " $owed " in *" gna-desk "*)
      MAIL_UNCONFIGURED=1
      _keep=""
      for _p in $owed; do [ "$_p" = gna-desk ] || _keep="$_keep $_p"; done
      owed="${_keep# }"; unset _keep _p
      say "fleet: gna-desk — NOT ARMED: no account row in $(mail_accounts_file)"
      say "fleet:   a desk with nothing to read is not an empty inbox; add one row (id + the names of"
      say "fleet:   its vault keys, never their values) and re-run: bin/fleet/fleet-ensure.sh ensure"
      ;;
    esac
  fi
  say "fleet: $AUTOBOOT_HOST owes (${AUTOBOOT_HOST_ROLES}): $owed"
  mkdir -p "$HOME/.config/systemd/user"
  materialize_tools
  [ "${CHECK_ONLY:-0}" = 1 ] || heart_bind
  web_app_dirs
  if [ "$CHECK_ONLY" = 1 ]; then
    say "fleet: (check) would materialize + raise: $owed"
    return 0
  fi
  # a unit whose script moved is named before it is re-rendered, so it is restarted after (F1)
  _stale_before=""
  for _p in $owed; do
    [ -n "$(unit_missing_paths "$HOME/.config/systemd/user/$(autoboot_unit_of "$_p")" | head -1)" ] && _stale_before="$_stale_before $_p"
  done
  # every seat that is raised can scan what it commits; said and not fatal, like the canary
  python3 -I "$SCRIPT_DIR/../engine/gitleaks_ensure.py" ensure \
    || say "fleet: secret scan — NOT ARMED: no gitleaks (bin/engine/prereq-ensure.sh gitleaks)"
  materialize_units "$owed"
  purge_stale_units "$owed"
  # Every raise re-measures this machine (the scheduler's 15-minute tick keeps it current): the fleet registry
  # is derived from these records, so a seat with none is a seat nothing knows about.
  bash "$SCRIPT_DIR/machine-record.sh" write || say "fleet: the capability record was not written (bin/fleet/machine-record.sh write)" >&2
  # Each seat writes only its own record, so this one also asks the others; the tick keeps both current.
  (cd "$SCRIPT_DIR/../.." && python3 -m ymir fleet collect) \
    || say "fleet: capability records — a seat could not be read (ymir fleet collect)" >&2
  _ens_home=""; . "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null && ymir_home_root _ens_home
  _cron="${_ens_home:-/nonexistent}/config/cron.yaml"
  [ ! -f "$_cron" ] || grep -Eq '^[^#]*nornir-job-fleet-jobs\.sh' "$_cron" \
    || say "fleet: capability records — NOT ARMED: no tick in $_cron (add: @every:15 bin/time/nornir-job-fleet-jobs.sh)"
  unset _cron
  linger_assert || return 1
  retire_manual_stack
  wire_mcp
  raise_units "$owed" || return 1
  for _p in $_stale_before; do
    systemctl --user reset-failed "$(autoboot_unit_of "$_p")" >/dev/null 2>&1 || true
    systemctl --user restart "$(autoboot_unit_of "$_p")" >/dev/null 2>&1 \
      && say "fleet: $(autoboot_unit_of "$_p") named a script that moved — re-rendered, reset and restarted"
  done
  unset _p _stale_before
  heart_doors --fix || true
  raise_home_backup
  raise_seat_lock
  raise_canary
  raise_registry
  raise_verify "$owed"
}

case "${1-}" in
  status) status ;;
  verify)
    if [ -x "$SCRIPT_DIR/../engine/ymir-autoboot.sh" ]; then
      shift; "$SCRIPT_DIR/../engine/ymir-autoboot.sh" verify "${1-}"
    else
      say "error: no ymir-autoboot.sh — the proof is missing" >&2
      exit 1
    fi
    ;;
  ensure) shift; while [ $# -gt 0 ]; do
      case "$1" in
        --well-url) WELL_URL="${2-}"; WELL_OVERRIDE="${2-}"; shift 2 ;;
        --check) CHECK_ONLY=1; shift ;;
        *) say "error: unknown flag $1" >&2; exit 2 ;;
      esac
    done; ensure ;;
  unit)
    shift
    p="${1-}"
    [ -n "$p" ] || { say "error: unit needs a program name (e.g. syn-watch)" >&2; exit 2; }
    if [ "$p" = gna-desk ] && ! mail_accounts_declared; then
      say "fleet: gna-desk — NOT ARMED: no account row in $(mail_accounts_file)" >&2
      exit 1
    fi
    web_app_dirs
    materialize_web_unit "$p" ;;
  doors)  # the heart's record doors on the tailnet (plan 405, F3): status, or --fix
    shift; autoboot_owed_roles AUTOBOOT_HOST_ROLES; heart_doors "${1-}"; exit $? ;;
  stale)  # owned units whose ExecStart script is missing (plan 405, F1): status, or --fix
    shift; autoboot_owed_roles AUTOBOOT_HOST_ROLES; web_app_dirs; stale_units "${1-}"; exit $? ;;
  wire)   # pi's record MCPs on the one road (plan 405, F7): write, or --check
    shift; autoboot_owed_roles AUTOBOOT_HOST_ROLES
    if [ "${1-}" = --check ]; then record_wiring check; exit $?; fi
    wire_mcp; exit $? ;;
  *) say "error: unknown command (status|ensure|verify|unit|doors|stale|wire)" >&2; exit 2 ;;
esac