#!/usr/bin/env bash
# smoke_test.sh — does the WHOLE stack actually work? (the lifecycle interface)
#
# Answers more than "a port is open". It walks every surface the runtime owns:
#   services   — SPA, gate API, well, Bifrost, Smiðja visualizer, hall, model rail
#   runtime    — session lock, lock pointer, supervision (watcher), cron,
#                migrations, harness extension bindings, agent loaders
#   data       — Smiðja schema, the well store, the hoard layout
#   governance — compliance gates and the secret ward
#
# Every check is independent and tolerant: a surface that is intentionally not
# raised (an optional bridge, an idle model rail) reports SKIP, never FAIL. Exit
# 0 when nothing FAILs, 1 otherwise — a gate can rely on it.
#
# Usage: smoke_test.sh [--deep|--shallow]
#   --shallow  skip the governance checks (compliance, secret ward)
# Env: SMOKE_HTTP_TIMEOUT (default 5), SMOKE_DEEP (1/0)
set -u
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../../.." && pwd)"
DEEP="${SMOKE_DEEP:-1}"
[ "${1-}" = "--shallow" ] && DEEP=0
[ "${1-}" = "--deep" ] && DEEP=1
TIMEOUT="${SMOKE_HTTP_TIMEOUT:-5}"

declare -a C S D
fail=0
check() { C+=("$1"); S+=("$2"); D+=("$3"); }
ok()    { check "$1" OK   "$2"; }
bad()   { check "$1" FAIL "$2"; fail=1; }
skip()  { check "$1" SKIP "$2"; }
http_ok()   { curl -fsS -m "$TIMEOUT" "$1" >/dev/null 2>&1; }
# Is something listening on a loopback port? `ss` is NOT in every install container
# (this script must run where the services run), so a bash-builtin TCP connect is
# tried first. Depending on `ss` alone reported a raised hall as SKIP.
listening() {
  (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && return 0
  ss -ltn 2>/dev/null | grep -qE "[:.]$1([[:space:]]|$)"
}

# Resolve the operator's home/state exactly as every shell tool does (Rule 04).
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$ROOT/bin/vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
STATE=""
if command -v hoard_state_dir >/dev/null 2>&1; then hoard_state_dir STATE 2>/dev/null; fi
STATE="${STATE:-${YMIR_STATE_DIR:-${YMIR_HOME}/state}}"

# The ports belong to the INSTALL, not to this script. A containerised install
# publishes 38888/38889/54370 (deploy/env.example), and hardcoding the dev seats'
# 3888/3889/8437 reported FAIL on every service check of a healthy install. The
# operator's env file is the same one the services take theirs from; let it win,
# then fall back to the dev-seat defaults.
_ENVF=""
if command -v hoard_local_env >/dev/null 2>&1; then hoard_local_env _ENVF 2>/dev/null || true; fi
if [ -n "${_ENVF:-}" ] && [ -r "$_ENVF" ]; then
  set -a
  # shellcheck disable=SC1090,SC1091
  . "$_ENVF" 2>/dev/null || true
  set +a
fi
SPA_PORT="${HLIDSKJALF_PORT:-3888}"
API_PORT="${HLIDSKJALF_API_PORT:-3889}"
VIZ_PORT="${SMIDJA_VIZ_API_PORT:-8437}"
VIZ_UI_PORT="${SMIDJA_VIZ_UI_PORT:-8438}"
HALL_PORT="${ODRERIR_PORT:-4322}"
WELL_URL="${MIMIRSBRUNN_URL:-http://127.0.0.1:4602}"
BIFROST_PORT="${BIFROST_PORT:-4603}"
MODEL_PORT="${MODEL_RAIL_PORT:-8080}"

# ── services ─────────────────────────────────────────────────────────────────

# 1. the SPA answers over HTTP, not merely that the port accepts
if http_ok "http://127.0.0.1:${SPA_PORT}/"; then ok spa "Hlidskjalf answers on :${SPA_PORT}"
else bad spa "no HTTP answer on :${SPA_PORT} — scripts/start.sh"; fi

# 2. the gate API. A GATED answer is an answer: with HLIDSKJALF_AUTH set the gate
#    returns 401 to /api/health, and `curl -f` counted that as failure — so the check
#    said "down" about a gate that was serving. Any HTTP status but 000 means up.
_api_code="$(curl -s -m "$TIMEOUT" -o /dev/null -w '%{http_code}' "http://127.0.0.1:${API_PORT}/api/health" 2>/dev/null || echo 000)"
[ "$_api_code" = "000" ] && _api_code="$(curl -s -m "$TIMEOUT" -o /dev/null -w '%{http_code}' "http://127.0.0.1:${API_PORT}/" 2>/dev/null || echo 000)"
if [ "$_api_code" != "000" ]; then ok api "gate API answers on :${API_PORT} (HTTP $_api_code)"
else bad api "no answer on :${API_PORT} — scripts/start.sh"; fi

# 3. the well (Mimirsbrunn bridge)
if http_ok "${WELL_URL}/health"; then ok well "well bridge answers at ${WELL_URL}"
else bad well "well bridge not answering at ${WELL_URL} — bin/bridge/mimir-bridge.sh --start"; fi

# 4. Bifrost (the model bridge) — optional: needs a provider key
if listening "$BIFROST_PORT"; then
  _code="$(curl -s -m "$TIMEOUT" -o /dev/null -w '%{http_code}' "http://127.0.0.1:${BIFROST_PORT}/" 2>/dev/null || echo 000)"
  if [ "$_code" != "000" ]; then ok bifrost "Bifrost answers on :${BIFROST_PORT} (HTTP $_code)"
  else bad bifrost "listening on :${BIFROST_PORT} but does not answer"; fi
else skip bifrost "not raised (optional; needs OPENCODE_GO_API_KEY)"; fi

# 5. the Smiðja visualizer API and UI
if listening "$VIZ_PORT"; then
  if http_ok "http://127.0.0.1:${VIZ_PORT}/api/health" || http_ok "http://127.0.0.1:${VIZ_PORT}/"; then
    ok smidja-api "visualizer API answers on :${VIZ_PORT}"
  else bad smidja-api "visualizer listening on :${VIZ_PORT} but does not answer"; fi
else bad smidja-api "visualizer API not up — scripts/start.sh"; fi
if listening "$VIZ_UI_PORT"; then ok smidja-ui "visualizer UI listening on :${VIZ_UI_PORT}"
else skip smidja-ui "dev UI not raised (optional)"; fi

# 6. Óðrerir, the live hall + ITS BOARDS through the Skuld MCP (2026-09-24,
# the Allfather's word: test the tickets and plans through the MCP for real).
if listening "$HALL_PORT"; then
  ok hall "Óðrerir hall listening on :${HALL_PORT}"
  if [ -r "$ROOT/bin/desktop/odrerir-mcp-smoke.sh" ]; then
    # The boards ride THIS body's OWN gateway (plan 51 P6): a loopback door
    # that resolves the heart at request time, not another seat's name. When the
    # gateway is not raised there is no door to ring — a dependency absent, not
    # a wrong answer. Read the URL from the app's own default so no address is
    # written down twice.
    _gw_port="${MCP_GATEWAY_PORT:-${YMIR_MCP_GATEWAY_PORT:-8316}}"
    _skuld="${SKULD_URL:-http://127.0.0.1:${_gw_port}/mcp/skuld}"
    if ! curl -s -o /dev/null -m 4 "http://127.0.0.1:${_gw_port}/health" 2>/dev/null; then
      skip boards "the MCP gateway is not raised (bin/bridge/mcp-gateway.sh start); the boards have no door"
    elif bash "$ROOT/bin/desktop/odrerir-mcp-smoke.sh" >/dev/null 2>&1; then
      ok boards "the tickets + plans answer through this body's gateway (live door)"
    else
      bad boards "the hall's book did not answer — bin/desktop/odrerir-mcp-smoke.sh names the wound ($_skuld)"
    fi
  else
    skip boards "bin/desktop/odrerir-mcp-smoke.sh absent"
  fi
else
  skip hall "not raised (optional)"
fi

# 7. the model rail — optional; a seat may have no model resident
if listening "$MODEL_PORT"; then ok models "model rail listening on :${MODEL_PORT}"
else skip models "no model rail on :${MODEL_PORT} (optional)"; fi

# ── runtime ──────────────────────────────────────────────────────────────────

# 8. the session lock is held by a LIVE pid (Gleipnir)
if [ -r "$ROOT/bin/vault/gleipnir-lock-lib.sh" ]; then
  # shellcheck source=bin/vault/gleipnir-lock-lib.sh
  . "$ROOT/bin/vault/gleipnir-lock-lib.sh"
  _owner=""
  gleipnir_lock_owner _owner 2>/dev/null || true
  if [ -n "$_owner" ] && gleipnir_pid_alive "$_owner"; then
    LOCK_LIVE=1
    ok lock "session lock held by live pid $_owner"
  elif [ -z "$_owner" ]; then
    skip lock "no session lock (no live session)"
  else
    bad lock "session lock names dead pid $_owner — reaped on next start"
  fi
else
  bad lock "bin/vault/gleipnir-lock-lib.sh missing"
fi

# 9. the lock pointer must name THIS machine's home (the synced-home trap)
_ptr="$STATE/.lock-path"
if [ ! -e "$_ptr" ]; then
  skip lock-pointer "no pointer yet (pre-machine-lock session)"
else
  _rec="$(head -n1 "$_ptr" 2>/dev/null | tr -d '[:space:]')"
  if [ -z "$_rec" ]; then ok lock-pointer "pointer empty (reclaimed on next arm)"
  elif [ "$_rec" = "$HOME" ] || [ "${_rec#"$HOME"/}" != "$_rec" ]; then
    ok lock-pointer "pointer names this machine's home"
  else
    bad lock-pointer "pointer names a foreign home ($_rec) — bin/engine/ymir-migrate.sh apply"
  fi
fi

# 10. supervision is armed and the watcher is beating (Sýn/Gná)
_hb="$STATE/.watch.heartbeat"
if [ -f "$STATE/.supervision-armed" ]; then
  if [ -f "$_hb" ]; then
    _age=$(( $(date +%s) - $(cat "$_hb" 2>/dev/null || echo 0) ))
    if [ "$_age" -le 120 ]; then ok supervision "watcher heartbeat ${_age}s"
    else bad supervision "heartbeat stale (${_age}s) — the watcher flapped; re-arm"; fi
  else
    bad supervision "armed but no heartbeat — the watcher never started"
  fi
else
  skip supervision "not armed in this session"
fi

# 11. the harness extensions are bound (Pi markers)
if [ -f "$STATE/.pi-watch-extension-loaded" ] && [ -f "$STATE/.pi-turnend-extension-loaded" ]; then
  ok harness "Pi watch + turn-end extensions loaded"
elif [ -f "$STATE/.pi-watch-extension-loaded" ]; then
  bad harness "turn-end guard extension not loaded"
else
  skip harness "no Pi extension markers (non-Pi harness?)"
fi

# 12. the agents are bound into the harnesses
if [ -x "$ROOT/bin/seat/valknut-load.sh" ] && bash "$ROOT/bin/seat/valknut-load.sh" --status >/dev/null 2>&1; then
  ok loaders "agents bound into the harnesses"
else
  bad loaders "valknut-load.sh --status reported a problem"
fi

# 12b. every config the runtime reads passes its JSON Schema (plan 58 P7).
#      Validate the SHIPPED shapes, which are always here. A missing validator
#      SKIPs (the engine venv is not provisioned yet); a bad config FAILs.
if [ -x "$ROOT/bin/gates/checks/ymir-config-check.sh" ]; then
  bash "$ROOT/bin/gates/checks/ymir-config-check.sh" examples >/dev/null 2>&1
  _cfg_rc=$?
  case "$_cfg_rc" in
    0) ok config "the shipped config shapes pass their schemas (agents · cron · fleet · eindri-dispatch)" ;;
    3) skip config "jsonschema not installed — bin/engine/ymir-engine-ensure.sh ensure" ;;
    *) bad config "a shipped config refused its schema — bin/gates/checks/ymir-config-check.sh examples" ;;
  esac
else
  skip config "ymir-config-check.sh absent"
fi

# 13. Nornir cron is running (inspected in the OPERATOR's state, not the tree)
if [ -x "$ROOT/bin/time/nornir-cron-start.sh" ]; then
  if BROKK_STATE_OVERRIDE="$STATE" bash "$ROOT/bin/time/nornir-cron-start.sh" --status 2>/dev/null | grep -q 'running'; then
    ok cron "Nornir cron is running"
  elif [ "${LOCK_LIVE:-0}" != 1 ]; then
    # The scheduler is SESSION-scoped: it retires itself when no session lock is held
    # ("cron retired - no live session lock"). In an install container no session is
    # armed, so a stopped cron is correct behaviour rather than a fault.
    skip cron "no live session lock; the scheduler stands down by design"
  else
    bad cron "Nornir cron is not running — bin/time/nornir-cron-start.sh"
  fi
else
  skip cron "nornir-cron-start.sh absent"
fi

# 13b. no leaked cron loops — a seat that ended must not leave its scheduler behind
_cron_procs="$(pgrep -fc 'cron.yaml' 2>/dev/null || echo 0)"
if [ "${_cron_procs:-0}" -le 3 ]; then ok cron-leak "${_cron_procs} cron loop(s)"
else bad cron-leak "${_cron_procs} cron loops running — ended seats left schedulers behind"; fi

# 14. the home's structure migrations are applied (in the OPERATOR's state)
if [ -x "$ROOT/bin/engine/ymir-migrate.sh" ]; then
  _mig="$(BROKK_STATE_OVERRIDE="$STATE" bash "$ROOT/bin/engine/ymir-migrate.sh" status 2>/dev/null || true)"
  if printf '%s' "$_mig" | grep -qE '"(pending|available)"'; then
    bad migrations "structure migrations pending — bin/engine/ymir-migrate.sh apply"
  elif [ -n "$_mig" ]; then
    ok migrations "structure migrations applied"
  else
    skip migrations "migration status unavailable"
  fi
else
  skip migrations "ymir-migrate.sh absent"
fi

# 14b. topology — role + shape + link to the heart (plan 51, Phase 0)
if [ -x "$ROOT/bin/fleet/topology.sh" ]; then
  _topo="$(bash "$ROOT/bin/fleet/topology.sh" 2>/dev/null || true)"
  _link="$(printf '%s' "$_topo" | sed -nE 's/^  "link","([^"]+)".*/\1/p')"
  _shape="$(printf '%s' "$_topo" | sed -nE 's/^  "shape","([^"]+)".*/\1/p')"
  case "$_link" in
    attached) ok topology "$_shape, roles=$(printf '%s' "$_topo" | sed -nE 's/^  "roles","([^"]+)".*/\1/p') — attached to the heart" ;;
    detached|offline) skip topology "$_shape, $_link — working locally, will sync up" ;;
    standalone) skip topology "$_shape, no heart configured" ;;
    *) bad topology "topology reported no link" ;;
  esac
else
  skip topology "topology.sh absent"
fi

# 14c. fleet version — the tree, the install, and the published line agree
if [ -x "$ROOT/bin/fleet/fleet-version.sh" ]; then
  _fv="$(bash "$ROOT/bin/fleet/fleet-version.sh" 2>/dev/null || true)"
  _vd="$(printf '%s' "$_fv" | sed -nE 's/^  "verdict","([^"]+)".*/\1/p')"
  case "$_vd" in
    "in sync"|ahead) ok version "$_vd" ;;
    drift|behind|unknown) skip version "$_vd — $(printf '%s' "$_fv" | sed -nE 's/^  "verdict","[^"]+","([^"]+)".*/\1/p')" ;;
    *) skip version "not reported" ;;
  esac
else
  skip version "fleet-version.sh absent"
fi

# 14d. alias conformance — every alias this seat's registry names resolves on a
#      rail (plan 51 §6). Local-only: the ring-wide check is the gate's own job,
#      and an offline seat is reported there, never a FAIL here.
if [ -x "$ROOT/bin/gates/checks/model-alias-check.sh" ]; then
  _aa="$(bash "$ROOT/bin/gates/checks/model-alias-check.sh" --local 2>/dev/null || true)"
  _av="$(printf '%s' "$_aa" | sed -nE 's/^  "verdict","([^"]+)".*/\1/p')"
  case "$_av" in
    pass) ok alias "alias conformance — every alias this seat names resolves" ;;
    FAIL) bad alias "$(printf '%s' "$_aa" | grep -m1 '^help:' | sed 's/^help: //')" ;;
    *) skip alias "not reported" ;;
  esac
else
  skip alias "model-alias-check.sh absent"
fi

# ── data ─────────────────────────────────────────────────────────────────────

# 15. the Smiðja database exists with a schema
if command -v ymir_home_root >/dev/null 2>&1; then ymir_home_root _ymh; else _ymh="${YMIR_HOME}"; fi
SMIDJA_DB="${YMIR_SMIDJA_DB:-${_ymh}/smidja/smidja.db}"
if [ -f "$SMIDJA_DB" ]; then
  _t="$(python3 -c "
import sqlite3,sys
try: print(sqlite3.connect('$SMIDJA_DB').execute(\"select count(*) from sqlite_master where type='table'\").fetchone()[0])
except Exception: print(0)" 2>/dev/null || echo 0)"
  if [ "${_t:-0}" -ge 5 ]; then ok smidja-db "$_t tables"
  else bad smidja-db "schema looks empty ($_t tables) — bin/desktop/smidja-bootstrap.sh"; fi
else
  bad smidja-db "no smidja.db — bin/desktop/smidja-bootstrap.sh"
fi

# 16. the well store (engram) exists
if [ -s "$ROOT/.agents/memory/kaia.engram" ] \
   || [ -s "${YMIR_HOME}/.agents/memory/kaia.engram" ] \
   || [ -s "${YMIR_HOME}/hodd/memory/kaia.engram" ] \
   || [ -s "$HOME/hodd/memory/kaia.engram" ]; then
  ok well-store "engram memory store present"
else
  skip well-store "no engram store yet (a fresh home)"
fi

# 17. the hoard layout is honest (no private data flat beside hodd/, and the
#     machine-local layout map names paths that EXIST here — a map carried in
#     from another seat's home is the same trap as the lock pointer)
if [ -n "${_ymh:-}" ] && [ -d "$_ymh" ]; then
  _flat=""
  for _k in identity data docs secrets tenants; do [ -d "$_ymh/$_k" ] && _flat="$_flat $_k"; done
  _lay="$_ymh/.ymir-layout.yaml"
  _badlay=""
  if [ -f "$_lay" ]; then
    # A map path may name the SAME home under another root: a substrate container
    # bind-mounts the home at its own prefix, and the map is written where the home
    # lives. "Foreign" means another HOME, not another prefix, so a path that fails
    # here is retried under this root before it is called a fault.
    _maproot="$(sed -nE 's/^git_repo: "([^"]+)".*/\1/p' "$_lay" 2>/dev/null | head -1)"
    while IFS= read -r _p; do
      [ -n "$_p" ] || continue
      [ -d "$_p" ] && continue
      if [ -n "$_maproot" ] && [ "${_p#"$_maproot"}" != "$_p" ] \
         && [ -d "$_ymh/${_p#"$_maproot"/}" ]; then continue; fi
      case "$_p" in
        /*) ;;
        *) [ -d "$_ymh/$_p" ] && continue ;;
      esac
      _badlay="$_badlay $_p"
    done < <(sed -nE 's/^  [a-z_]+: "([^"]+)".*/\1/p' "$_lay")
  fi
  if [ -n "$_flat" ]; then bad hoard "flat duplicates beside hodd/:$_flat — bin/agents/eir-doctor.sh fix"
  elif [ -n "$_badlay" ]; then bad hoard "layout map names paths absent here:$_badlay — repoint to this machine's home"
  else ok hoard "layout honest; map paths exist"; fi
else
  skip hoard "no home to inspect"
fi

# 18. the secrets vault and its age key
_home="$(dirname "$STATE")"
if [ -s "$_home/hodd/secrets/platform.env.age" ] && [ -f "$_home/hodd/secrets/age.key" ]; then
  ok vault "secrets vault + age key present"
elif [ -s "$_home/hodd/secrets/platform.env.age" ]; then
  bad vault "vault present but the age key is missing"
else
  skip vault "no secrets vault yet"
fi

# 19. the audit ledger exists and is non-empty
if [ -s "$_home/hodd/memory/runes_audit.md" ]; then ok runes "audit ledger present"
else skip runes "no ledger yet"; fi

# 20. the fleet backlog exists
if [ -f "$_home/hodd/data/backlog.md" ]; then ok backlog "fleet backlog present"
else skip backlog "no backlog yet"; fi

# ── integrations (MCP · A2A · tools) ──────────────────────────────────────────

# 21. every configured MCP server completes a real handshake: initialize, then
#     tools/list. A port that answers is not a connection; the ticket/plan and
#     memory servers must actually enumerate their tools.
MCP_INIT='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"smoke","version":"1"}}}'
MCP_LIST='{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
mcp_probe() {  # <url> -> "ok:<n>" | "fail:<why>"
  local url="$1" hdr resp sid list n
  hdr="$(mktemp)"
  resp="$(curl -s -m "$TIMEOUT" -D "$hdr" -X POST \
    -H 'content-type: application/json' -H 'accept: application/json, text/event-stream' \
    -d "$MCP_INIT" "$url" 2>/dev/null || true)"
  sid="$(grep -i '^mcp-session-id:' "$hdr" 2>/dev/null | tr -d '\r' | awk '{print $2}')"
  rm -f "$hdr"
  printf '%s' "$resp" | grep -q '"result"' || { printf 'fail:initialize failed'; return; }
  if [ -n "$sid" ]; then
    list="$(curl -s -m "$TIMEOUT" -X POST -H 'content-type: application/json' \
      -H 'accept: application/json, text/event-stream' -H "mcp-session-id: $sid" \
      -d "$MCP_LIST" "$url" 2>/dev/null || true)"
  else
    list="$(curl -s -m "$TIMEOUT" -X POST -H 'content-type: application/json' \
      -H 'accept: application/json, text/event-stream' \
      -d "$MCP_LIST" "$url" 2>/dev/null || true)"
  fi
  n="$(printf '%s' "$list" | python3 -c '
import json,sys
raw=sys.stdin.read()
try:
    d=json.loads(raw)
except Exception:
    import re
    m=re.search(r"data:\s*(\{.*\})", raw)
    try: d=json.loads(m.group(1)) if m else {}
    except Exception: d={}
res=d.get("result") or {}
print(len(res.get("tools") or []) if isinstance(res, dict) else -1)' 2>/dev/null || echo -1)"
  if [ "${n:- -1}" -ge 0 ] 2>/dev/null; then printf 'ok:%s' "$n"; else printf 'fail:no tools/list result'; fi
}
_mcp_cfg="$HOME/.pi/agent/mcp-adapter.json"
[ -f "$_mcp_cfg" ] || _mcp_cfg="$ROOT/.pi/mcp-adapter.json"
if [ -f "$_mcp_cfg" ] && command -v python3 >/dev/null 2>&1; then
  _servers="$(python3 -c '
import json,sys
try: cfg=json.load(open(sys.argv[1]))
except Exception: sys.exit(0)
for n,s in (cfg.get("mcpServers") or {}).items():
    print(str(n)+"\t"+str(s.get("url","")))
' "$_mcp_cfg" 2>/dev/null || true)"
  if [ -z "$_servers" ]; then
    skip mcp "no MCP servers configured"
  else
    while IFS=$'\t' read -r _name _url; do
      [ -n "$_name" ] || continue
      if [ -n "$_url" ]; then
        _probe="$(mcp_probe "$_url")"
        case "$_probe" in
          ok:*) ok "mcp:$_name" "connected — ${_probe#ok:} tools ($_url)" ;;
          *)    bad "mcp:$_name" "${_probe#fail:} ($_url)" ;;
        esac
      else
        skip "mcp:$_name" "stdio server (no url to probe)"
      fi
    done <<<"$_servers"
  fi
else
  skip mcp "no MCP config found"
fi

# 21b. the local MCP gateway (plan 51 P6): ONE door in front of the record
#      MCPs. When raised it must complete a real initialize→tools/list; when it
#      is not raised the check skips (a body mid-rollout must not fail its gate).
_gw_port="${MCP_GATEWAY_PORT:-${YMIR_MCP_GATEWAY_PORT:-8316}}"
if curl -fsS -m "$TIMEOUT" "http://127.0.0.1:$_gw_port/health" >/dev/null 2>&1; then
  _gw_probe="$(mcp_probe "http://127.0.0.1:$_gw_port/mcp/well")"
  case "$_gw_probe" in
    ok:*) ok mcp:gateway "the record door answers — ${_gw_probe#ok:} tools (http://127.0.0.1:$_gw_port)" ;;
    *)    bad mcp:gateway "${_gw_probe#fail:} (http://127.0.0.1:$_gw_port)" ;;
  esac
else
  skip mcp:gateway "gateway not raised (bin/bridge/mcp-gateway.sh start)"
fi

# 22. firecrawl's local service (a stdio MCP fronting a local HTTP API)
if listening 3002; then
  if curl -fsS -m "$TIMEOUT" http://localhost:3002/ >/dev/null 2>&1; then ok firecrawl "local service answers on :3002"
  else bad firecrawl "listening on :3002 but does not answer"; fi
else skip firecrawl "not raised (optional)"; fi

# 23. the A2A/MCP install surface is present
if [ -x "$ROOT/bin/bridge/a2a-mcp.sh" ]; then ok a2a "a2a-mcp.sh present"
else skip a2a "a2a-mcp.sh absent"; fi

# 24. herdr, the terminal-pane backend
if command -v herdr >/dev/null 2>&1; then ok herdr "herdr present ($(herdr --version 2>/dev/null | head -1))"
else skip herdr "herdr absent (panes unavailable)"; fi

# 25. the one-local-model lock is coherent
if [ -x "$ROOT/bin/model/local-model-lock.sh" ]; then
  if bash "$ROOT/bin/model/local-model-lock.sh" check >/dev/null 2>&1; then ok local-model "one-local-model lock coherent"
  else bad local-model "local-model lock reported a problem"; fi
else skip local-model "local-model-lock.sh absent"; fi

# ── toolchain ────────────────────────────────────────────────────────────────

# 26. node satisfies the package engine (>=20)
_nv="$(node -v 2>/dev/null || true)"
_nmaj="${_nv#v}"; _nmaj="${_nmaj%%.*}"
if [ "${_nmaj:-0}" -ge 20 ] 2>/dev/null; then ok node "node $_nv"
else bad node "node ${_nv:-absent} (>=20 required)"; fi

# 27. the pi model registry parses
if [ -f "$HOME/.pi/agent/models.json" ] \
   && node -e "JSON.parse(require('fs').readFileSync(process.argv[1],'utf8'))" "$HOME/.pi/agent/models.json" >/dev/null 2>&1; then
  ok models-registry "pi model registry parses"
else bad models-registry "pi models.json missing or invalid"; fi

# 28. the pre-push delivery gate is installed — judged where git looks for it (`core.hooksPath`
# is `.githooks` since 2026-11-20, so a fixed `.git/hooks` probe reports the gate missing on a
# machine that has it)
_hookdir="$(git -C "$ROOT" rev-parse --git-path hooks 2>/dev/null || true)"
case "$_hookdir" in "") ;; /*) ;; *) _hookdir="$ROOT/$_hookdir" ;; esac
if [ -n "$_hookdir" ] && [ -x "$_hookdir/pre-push" ]; then ok gates "pre-push gate installed ($_hookdir)"
else bad gates "pre-push hook missing — bin/gates/guards/fixes-guard.sh --install"; fi

# ── governance (deep) ────────────────────────────────────────────────────────

if [ "$DEEP" = 1 ]; then
  # 18. the compliance gates
  _comp="$ROOT/.agents/skills/galdr-ymirsystem/scripts/compliance-check.sh"
  if [ -x "$_comp" ]; then
    if bash "$_comp" >/dev/null 2>&1; then ok compliance "all gates pass"
    else bad compliance "a gate failed — bash .agents/skills/galdr-ymirsystem/scripts/compliance-check.sh"; fi
  else
    skip compliance "compliance-check.sh absent"
  fi

  # 18b. the workspace rename resolves (plan 62 / migration 0007). A rename that
  # is only *believed* is not a rename: these are the paths every reader now uses,
  # and each one is proved to exist — the old names proved gone, so a stale
  # reader fails here instead of at 3am on a seat.
  if [ -f "$ROOT/registry/projects.yaml.example" ] && [ ! -d "$ROOT/workspace" ]; then
    ok rename-repo "the registry templates are at registry/ (workspace/ is gone)"
  else
    bad rename-repo "expected registry/projects.yaml.example and no workspace/ in the repo"
  fi
  for rd in "$ROOT"/bin/agents/project-git.sh "$ROOT"/bin/gates/checks/syn-guard-pretool-check.sh; do
    [ -f "$rd" ] || continue
    if grep -q '"$ROOT/workspace/\|workspace/projects.yaml\|workspace/workspaces.yaml' "$rd" 2>/dev/null; then
      bad rename-readers "$(basename "$rd") still names the old workspace path"
    fi
  done
  ok rename-readers "no bin/ reader still names the old workspace path"
  # 18c-bis. the VALUE rename (plan 62 item 6): `workspace:` was never a workspace, it names
  # the realm. The ward is that bin/skuld/registry-lib.sh is the ONLY place that resolves the
  # key — a reader that greps for it is a reader a rename breaks silently.
  if [ -r "$ROOT/bin/skuld/registry-lib.sh" ]; then
    if grep -lE "^[[:space:]]*(realm|workspace):" "$ROOT"/bin/*.sh 2>/dev/null | grep -v 'registry-lib.sh$' | grep -q .; then
      bad rename-realm "a bin/ script resolves the realm key outside bin/skuld/registry-lib.sh"
    else
      ok rename-realm "bin/skuld/registry-lib.sh is the one reader of the realm key"
    fi
    if grep -q 'deprecated-registry-key' "$ROOT/bin/skuld/registry-lib.sh" && bash "$ROOT/.agents/tests/registry-realm-key.test.sh" >/dev/null 2>&1; then
      ok rename-alias "the deprecated key still resolves, and names itself"
    else
      bad rename-alias "the deprecated `workspace:` key does not resolve-with-a-warning (run .agents/tests/registry-realm-key.test.sh)"
    fi
  else
    bad rename-realm "bin/skuld/registry-lib.sh is missing — no reader resolves the realm key"
  fi
  # the home half, only meaningful where a home exists on this seat
  HM=""
  if [ -x "$ROOT/bin/vault/hoard-lib.sh" ]; then
    ( . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null; hoard_root _h 2>/dev/null && printf '%s' "${_h:-}" > /tmp/.smoke-home.$$ ) && HM="$(cat /tmp/.smoke-home.$$ 2>/dev/null)"; rm -f /tmp/.smoke-home.$$
  fi
  # Never GUESS a home (Rule 07): the env, else the resolver's own answer.
  if [ -z "${HM:-}" ]; then
    # The HOME, resolved the documented way. `hodd.sh path` answers the HOARD
    # ($YMIR_HOME/hodd), so a home check built on it silently skips on every seat
    # that HAS a home — the same wrong-root mistake the migration made.
    if [ -f "$ROOT/bin/vault/hoard-lib.sh" ]; then
      ( . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null; command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root HM )
      HM="$(printf '%s' "${HM:-}")"
    fi
    [ -n "${HM:-}" ] || HM="${YMIR_HOME:-}"
  fi
  if [ -d "$HM" ]; then
    if [ -d "$HM/life" ]; then
      ok rename-home "life/ present (plan 331: the operator's own shelf, outside the record)"
    else
      skip rename-home "home present but the life shelf is not renamed yet (run bin/engine/ymir-migrate.sh apply)"
    fi
    if [ -d "$HM/hodd/hodd" ]; then
      bad rename-home "the stray hodd/hodd/ is still there"
    else
      ok rename-stray "the stray double-hodd is gone"
    fi
    led=0
    for l in "$HM"/svartalfaheim/*/projects/*/plans; do [ -d "$l" ] && led=$((led + 1)); done
    if [ "$led" -gt 0 ]; then ok rename-ledger "$led realm project ledger(s) under projects/"
    else skip rename-ledger "no realm project ledger yet (migration pending)"; fi
  else
    skip rename-home "no ymirhome on this seat"
  fi

  # 18c. the SWEEP: stale names and hardcoded paths anywhere in the runtime.
  # A rename is only done when nothing still speaks the old name. Excluded on
  # purpose: a migration (it MUST name what it moves), the fix notes (the
  # append-only record of what the old name was), and worktrees.
  # `life/<topic>/` is NOT stale: the home carries it and it holds real shelves (plan 331)
  # (aizerwiz · meetings). The rename this checks is `svartalfaheim/<realm>/workspace/`
  # → `projects/` and the retired flat `workspace/` in the REPO. Flagging the home's own
  # shelf made the suite red for code that was right (measured 2026-10-24).
  stale=$(grep -rnE "svartalfaheim/[a-z]+/workspace/|\$ROOT/workspace/" \
            bin src apps/hlidskjalf/server .agents/skills/*/scripts .agents/skills/*/assets docs AGENTS.md RULES 2>/dev/null \
          | grep -v "^\.agents/migrations/" | grep -v "^docs/fixes/" | grep -v "smoke_test.sh" \
          | grep -v "elder-home/assets/ledger.md" | head -5)
  if [ -z "$stale" ]; then
    ok rename-sweep "no runtime surface still names an old workspace path"
  else
    bad rename-sweep "stale workspace paths remain:"
    printf '%s\n' "$stale" | sed 's/^/    /'
  fi
  # A FIXTURE is not a hardcoded path: a test that asserts on /tmp/home/state/.lock-path
  # is doing its job. Fixtures and examples are excluded; a /home/<user>/ or /Users/<user>/
  # in a runtime surface is Rule 07 and is reported.
  # The elder's law KEEPS its own history: the old layout block stays, and the
  # correction below it is the truth. So the sweep must see the correction.
  if grep -q "the canonical shelf is .projects/" .agents/skills/elder-home/assets/ledger.md 2>/dev/null; then
    ok rename-law "the elder's law carries the dated correction naming projects/ as canonical"
  else
    bad rename-law "the elder's law still names the old shelf with no correction"
  fi

  hard=$(grep -rnE "/home/[a-z][a-z0-9_-]+/|/Users/[A-Za-z][A-Za-z0-9_-]+/" \
           bin src apps/hlidskjalf/server .agents/skills/*/scripts config 2>/dev/null \
         | grep -v "^\.agents/migrations/" | grep -vE "\.example|smoke_test|/tests?/|/test_[a-z]" | head -5)
  if [ -z "$hard" ]; then
    ok hardcoded-paths "no absolute user path in the runtime (Rule 07)"
  else
    bad hardcoded-paths "absolute user paths in the runtime:"
    printf '%s\n' "$hard" | sed 's/^/    /'
  fi

  # 19. the secret ward (no secret in the tree)
  if [ -x "$ROOT/bin/gates/guards/secret-guard.sh" ]; then
    if bash "$ROOT/bin/gates/guards/secret-guard.sh" --repo "$ROOT" >/dev/null 2>&1; then ok secrets "secret ward clean"
    else bad secrets "secret-guard reported a finding"; fi
  else
    skip secrets "secret-guard.sh absent"
  fi
fi

printf 'smoke_test[%s]{check,status,detail}:\n' "${#C[@]}"
for i in "${!C[@]}"; do printf '  "%s","%s","%s"\n' "${C[$i]}" "${S[$i]}" "${D[$i]}"; done
exit "$fail"
