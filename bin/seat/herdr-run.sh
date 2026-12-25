#!/usr/bin/env bash
# herdr-run.sh — raise an Eindri in herdr, by the grain that fits the errand.
#
# An Eindri is a delegated hand (AGENTS.md; docs/lore.md §II). Two roads seat one,
# and each fits its own country:
#
#   TAB      one tab in this home's workspace. Durable, ordinary, the default.
#            Use when the work will outlast the moment — a task with a worktree.
#   SPACE    a disposable workspace holding exactly this one errand, torn down
#            when it is done. Use when the work should leave no trace in the
#            workspace you are living in. Needs herdr 0.8.0+ (the projection
#            floor: below it, projected cleanup can steal the active workspace).
#
# And the first law, before either: a SHORT ERRAND IS DONE IN HAND. A question, a
# one-line check, a lookup — those are answered directly. Only a TASK earns a
# smith, because a smith costs a context, a seat, and your attention.
#
# Hermes' skill is the `ymir` thjazi asset; the role chooser is `bin/agents/eindri-role.sh`.
#
# Usage:
#   bin/seat/herdr-run.sh available                      # can we use herdr right now?
#   bin/seat/herdr-run.sh seat-available                 # can an Eindri be seated from here (in a pane, or on the running server)?
#   bin/seat/herdr-run.sh worth-a-smith "<errand>"       # is this an errand at all?
#   bin/seat/herdr-run.sh eindri [NAME] [--role R | --role-guess R] [--kind K] [--model M] [--space]
#       [--sender "<origin>"] -- "<task>"      who is answered (default: this session; bin/agents/sender.sh)
#       --kind pi|opencode|claude WINS over config/agents.yaml and the model's provider (plan 262); a kind the
#       home names in config/harness-kinds is seated by its adapter (bin/seat/harness-kind.sh), e.g. sdk-tui
#       --effort low..max reaches an adapter that takes it (sdk-tui); the other kinds ignore it
#   bin/seat/herdr-run.sh run <name> -- <command...>     # a command in a pane
#   bin/seat/herdr-run.sh agent-status                   # who stands, and in what state
#   bin/seat/herdr-run.sh close-all                      # clear the tabs/panes we made
#   bin/seat/herdr-run.sh --version
#
# Env:
#   YMIR_HERDR_PANES=0      force inline even inside herdr
#   YMIR_HERDR_KIND=pi      the agent kind raised for `eindri`
#   YMIR_HERDR_AGENT_WAIT=1 wait for the Eindri to reach done before returning
#   YMIR_HERDR_SETTLE=300   seconds to wait for a step before declaring it hung
set -u


VERSION="2.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"

# The roots that live OUTSIDE the code tree: this machine's records and the
# runtime state belong to the home the operator chose at installation, never in
# the tree — a packaged install replaces its tree on upgrade (Rule 04).
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  _yr="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _yc in "$_yr/hoard-lib.sh" "$_yr/../vault/hoard-lib.sh" "$_yr/../../vault/hoard-lib.sh"; do
    [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yr _yc
fi
hoard_state_dir YMIR_STATE_DIR
hoard_data_dir YMIR_DATA_DIR
STATE_DIR="${BROKK_STATE_OVERRIDE:-$YMIR_STATE_DIR}"
TAB_LOG="$STATE_DIR/herdr-seats"
SETTLE="${YMIR_HERDR_SETTLE:-300}"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
ACTION="${1:-available}"; shift || true

have() { command -v "$1" >/dev/null 2>&1; }

# herdr --session is the ONLY reliable router: HERDR_SESSION alone silently
# falls back to whichever server is already bound (Brokk .agents/skills/herdr-panes/assets/herdr-backend.md,
# "Session targeting"). We always pass the flag explicitly.
HDR_SESSION="${HERDR_SESSION:-}"
# One backend, two names: upstream ships `herdr`, the Omarchy/Þjazi layer calls
# the same binary `hdr`. Resolve once so both hosts share this code path.
HDR_BIN="${HDR:-$(command -v herdr || command -v hdr || printf 'herdr')}"
hdr() { if [ -n "$HDR_SESSION" ]; then "$HDR_BIN" --session "$HDR_SESSION" "$@"; else "$HDR_BIN" "$@"; fi; }

# THE ONE NAME (plan 460): an Eindri's pane label, tab label and herdr agent name are all `eindri:<errand>`
# (bin/seat/herdr-names.sh). A caller that already passes a name in the grammar (review:<pr>, nornir:<job>)
# keeps it. The errand id itself ($NAME) is unchanged everywhere else: files, env, meta, the watch.
. "$SCRIPT_DIR/herdr-names.sh"
seat_hname() {  # <errand> -> its herdr name
  if herdr_name_ok "$1"; then printf '%s\n' "$1"; else herdr_name eindri "$1"; fi
}
name_seat() {  # <pane> — pane label and agent name, both; a herdr without a verb keeps the other
  hdr pane rename "$1" "$HNAME" >/dev/null 2>&1 || true
  hdr agent rename "$1" "$HNAME" >/dev/null 2>&1 || true
}

# The agent's own state and readiness come from the shared lib, so the launcher and its test read
# herdr the same way (plan 291 row 5).
[ -r "$SCRIPT_DIR/agent-state-lib.sh" ] && . "$SCRIPT_DIR/agent-state-lib.sh"

can_use_herdr() {
  [ "${YMIR_HERDR_PANES:-1}" = "1" ] || return 1
  [ "${HERDR_ENV:-}" = "1" ] || return 1
  have herdr || have hdr || return 1
  return 0
}

# An Eindri may also be seated from OUTSIDE a pane (2026-12-13, Bilskirnir): a hall that runs as a systemd service is
# never inside a pane, so HERDR_ENV is never set there, yet the herdr server answers on the same machine. Refusing it
# meant no worker could ever be sent out from Bilskirnir ("no herdr session — cannot seat an Eindri"). Only the
# `eindri` verb takes this road: `run` keeps running a step inline when it is not in a pane, so a scheduled job never
# grows a tab. YMIR_HERDR_OUTSIDE=0 keeps the old in-pane-only rule.
can_seat_eindri() {
  can_use_herdr && return 0
  [ "${YMIR_HERDR_PANES:-1}" = "1" ] || return 1
  [ "${YMIR_HERDR_OUTSIDE:-1}" = "1" ] || return 1
  have herdr || have hdr || return 1
  herdr_server_answers
}

herdr_server_answers() {
  hdr status --json 2>/dev/null | python3 -c '
import json,sys
try:
    s=(json.load(sys.stdin).get("server") or {})
    sys.exit(0 if s.get("running") and s.get("compatible", True) else 1)
except Exception:
    sys.exit(1)' 2>/dev/null
}

current_pane() {
  printf '%s' "${HERDR_PANE_ID:-}"
}

# Which workspace this home's children belong in. One workspace per env home;
# the pane we sit in names it, else the injected workspace id.
home_workspace() {
  [ -n "${HERDR_WORKSPACE_ID:-}" ] && { printf '%s' "$HERDR_WORKSPACE_ID"; return 0; }
  if [ "${HERDR_ENV:-}" != "1" ]; then
    # Outside a pane there is no "current" pane to read: seat in the workspace the home names
    # (YMIR_HERDR_WORKSPACE, a label or an id), else the arm's ("arm"), where the helm sees its workers;
    # none found prints nothing and herdr takes its own default.
    hdr workspace list 2>/dev/null | python3 -c '
import json,sys
want=sys.argv[1]
try:
    ws=((json.load(sys.stdin).get("result") or {}).get("workspaces") or [])
    for w in ws:
        if want in (w.get("label"), w.get("workspace_id")):
            print(w.get("workspace_id") or ""); break
except Exception:
    pass' "${YMIR_HERDR_WORKSPACE:-arm}" 2>/dev/null
    return 0
  fi
  hdr pane current 2>/dev/null | python3 -c '
import json,sys
try:
    d = json.load(sys.stdin); p = d.get("result", {}).get("pane", {})
    print(p.get("workspace_id") or "")
except Exception:
    pass' 2>/dev/null
}

# The projection floor: a disposable workspace per errand needs herdr 0.8.0+,
# below which a workspace-emptying close can steal the active workspace.
space_supported() {
  local protocol version
  protocol="$(hdr status --json 2>/dev/null | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); print((d.get("client") or {}).get("protocol") or "")
except Exception:
    pass' 2>/dev/null)"
  version="$(hdr status --json 2>/dev/null | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); print((d.get("client") or {}).get("version") or "")
except Exception:
    pass' 2>/dev/null)"
  # protocol 19 is the structural signal for the 0.8.0 floor (0.8.0 reports 19).
  case "$protocol" in ''|*[!0-9]*) ;; *) [ "$protocol" -ge 19 ] && return 0 ;; esac
  case "$version" in
    0.8.*|0.9.*|1.*|[1-9].*) return 0 ;;
  esac
  return 1
}

# The first law: is this worth a smith at all? A question, a lookup, a one-line
# check is done in hand. A task — work with an artifact, a worktree, a life
# beyond the answer — earns a seat.
worth_a_smith() {
  local text; text="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')"
  [ -n "$text" ] || { printf 'worth[1]{verdict,why}:\n  "no","empty"\n'; return 1; }
  local words; words="$(printf '%s' "$text" | wc -w | tr -d ' ')"
  # A question or a lookup is answered in hand only when it is SHORT and reads as one: it opens like one or
  # ends in "?". A long brief that quotes a question is still a brief (plan 369 item 15).
  if [ "$words" -lt 25 ]; then
    case "${text%"${text##*[![:space:]]}"}" in
      *\?|what\ *|why\ *|when\ *|where\ *|who\ *|how\ many*|how\ much*|show\ me*|tell\ me*|explain\ *|whats\ *|what\'s\ *)
        printf 'worth[1]{verdict,why,words}:\n  "no","a question — answer it in hand",%s\n' "$words"; return 1 ;;
    esac
  fi
  # A task names an artifact or an act of making.
  case "$text" in
    *build*|*fix*|*implement*|*refactor*|*write*|*create*|*add*|*migrate*|*port*|*test*|*review*|*research*|*audit*|*plan*|*design*|*document*|*investigate*|*compare*|*draft*|*forge*|*set\ up*|*install*)
      if [ "$words" -ge 4 ]; then
        printf 'worth[1]{verdict,why,words}:\n  "yes","a task with an artifact",%s\n' "$words"; return 0
      fi
      printf 'worth[1]{verdict,why,words}:\n  "no","too brief to seat a smith",%s\n' "$words"; return 1 ;;
  esac
  if [ "$words" -ge 24 ]; then
    printf 'worth[1]{verdict,why,words}:\n  "yes","substantial errand",%s\n' "$words"; return 0
  fi
  printf 'worth[1]{verdict,why,words}:\n  "no","short errand — do it in hand",%s\n' "$words"; return 1
}

# Seat an Eindri in a TAB of this home's workspace (the durable road).
# The reply carries result.tab.tab_id and result.root_pane.pane_id.
# A worker must never contend for the primary's helm, and must never write the
# primary's lock POINTER either. Both are keyed off the state dir, so the seat
# gets its own: BROKK_MACHINE_STATE_DIR resolves its lock
# (bin/vault/gleipnir-lock-lib.sh), and BROKK_STATE_OVERRIDE resolves the state the
# pi extension reads the `.lock-path` pointer from. Setting only the former left
# the pointer shared: a seat wrote its own pointer over the primary's, the
# primary's extension read the seat's lock, called itself read-only, and
# supervision died (watcher: FAILED ... no longer owns the lock, 2026-09-23).
seat_state_dir() {  # <name> -> the seat's private state dir
  local name=${1:-eindri}
  printf '%s/ymir/seats/%s' "${XDG_STATE_HOME:-$HOME/.local/state}" "$name"
}
seat_state_env() {  # <name> -> KEY=VALUE for the machine lock (kept for callers)
  printf 'BROKK_MACHINE_STATE_DIR=%s' "$(seat_state_dir "${1:-eindri}")"
}

# Resolve a role to its figure file. The chooser (bin/agents/eindri-role.sh) and
# config/agents.yaml speak SHORT roles (kvasir, sindri, bragi); the roster files
# carry the craft in the name (kvasir-scout.md, sindri-developer.md,
# bragi-marketer.md). Exact match first, then the short-role prefix.
role_file_for() {  # <role> -> path on stdout, non-zero when none
  local role=${1:-} f
  [ -n "$role" ] || return 1
  f="$ROOT/.agents/agents/$role.md"
  [ -r "$f" ] && { printf '%s' "$f"; return 0; }
  for f in "$ROOT/.agents/agents/$role"*.md; do
    [ -r "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

# Refuse a seat that would resolve the primary's helm. seat_state_env always
# lands under seats/<name>, so this is an assertion against future regressions,
# not a live collision — a silent collision is what let the watcher die.
seat_guard() {  # <name>; non-zero if the seat would share the primary's lock
  local name=${1:-eindri} seat_dir primary_dir
  seat_dir="$(seat_state_dir "$name")"
  primary_dir="${BROKK_MACHINE_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir}"
  [ "$seat_dir" != "$primary_dir" ]
}

# One local inference at a time per machine (bin/model/local-model-lock.sh). A seat
# whose resolved model is local must not start when the host is at capacity —
# this is the law the lock exists for and that no seat road once called, which
# let three agents infer against one rail at once. Non-zero = at capacity.
local_model_guard() {  # <model-string>
  case "${1:-}" in
    *llama*)
      [ -x "$SCRIPT_DIR/../model/local-model-lock.sh" ] || return 0
      "$SCRIPT_DIR/../model/local-model-lock.sh" check >/dev/null 2>&1
      ;;
    *) return 0 ;;
  esac
}

# THE PIN, CARRIED INTO EVERY PANE (plan 435 item 2; P-0171). The herdr server is long-lived and
# inherits the profile it was started from — an old `BROKK_HOME` and `BROKK_ROOT_OVERRIDE=~/ymir` made
# every pane it spawned resolve Ymir from a working tree, not the pin. The server's environment cannot
# be repaired without closing every pane, so the pane spawner states the pin for each child instead.
pin_env_args() {
  local pin="" home=""
  [ -r "$SCRIPT_DIR/../pi/arm-pin-lib.sh" ] && . "$SCRIPT_DIR/../pi/arm-pin-lib.sh"
  declare -f arm_pin_dir >/dev/null 2>&1 && arm_pin_dir pin 2>/dev/null
  [ -n "$pin" ] || return 0
  declare -f ymir_home_root >/dev/null 2>&1 && ymir_home_root home 2>/dev/null
  [ -n "$home" ] || home="${YMIR_HOME:-}"
  printf -- '--env BROKK_ROOT_OVERRIDE=%s ' "$pin"
  [ -n "$home" ] && printf -- '--env BROKK_HOME=%s ' "$home"
}

# A WORKER NEVER READS THE MACHINE'S TELEGRAM BOT: Claude's telegram plugin is pointed at an empty
# state dir, so a worker's session cannot take the arm holder's poller (bin/notify/telegram-reader.sh).
seat_tab() {  # <name> <cwd> [<label>] -> prints "<tab_id> <pane_id>"
  local name=$1 cwd=$2 label=${3:-$1} ws out env_arg
  env_arg="$(seat_state_dir "$name")"
  mkdir -p "$env_arg" 2>/dev/null || true   # the seat dir exists before the pane reads it (nornir seat guard)
  ws="$(home_workspace)"
  if [ -n "$ws" ]; then
    out="$(hdr tab create --workspace "$ws" --cwd "$cwd" --label "$label" \
      --env "BROKK_MACHINE_STATE_DIR=$env_arg" --env "BROKK_STATE_OVERRIDE=$env_arg" --env "TELEGRAM_STATE_DIR=$env_arg/no-telegram" $(pin_env_args) \
      --env "YMIR_ERRAND_ID=$name" --env "YMIR_SMITH=$name" --env "YMIR_DELIVERY_MODE=${DELIVERY:-branch}" --env "PATH=$ROOT/bin/forge/smith-bin:$PATH" 2>/dev/null)"
  else
    out="$(hdr tab create --cwd "$cwd" --label "$label" \
      --env "BROKK_MACHINE_STATE_DIR=$env_arg" --env "BROKK_STATE_OVERRIDE=$env_arg" --env "TELEGRAM_STATE_DIR=$env_arg/no-telegram" $(pin_env_args) \
      --env "YMIR_ERRAND_ID=$name" --env "YMIR_SMITH=$name" --env "YMIR_DELIVERY_MODE=${DELIVERY:-branch}" --env "PATH=$ROOT/bin/forge/smith-bin:$PATH" 2>/dev/null)"
  fi
  printf '%s' "$out" | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); r=d.get("result", {})
    tab=(r.get("tab") or {}).get("tab_id") or ""
    pane=(r.get("root_pane") or {}).get("pane_id") or ""
    print(tab, pane)
except Exception:
    pass' 2>/dev/null
}

# Seat an Eindri in a DISPOSABLE workspace (the projection road). One errand,
# one space, torn down when the errand ends.
seat_space() {  # <name> <cwd> -> prints "<workspace_id> <tab_id> <pane_id>"
  local name=$1 cwd=$2 out d
  d="$(seat_state_dir "$name")"
  out="$(hdr workspace create --cwd "$cwd" --label "ymir:$name" \
    --env "BROKK_MACHINE_STATE_DIR=$d" --env "BROKK_STATE_OVERRIDE=$d" --env "TELEGRAM_STATE_DIR=$d/no-telegram" $(pin_env_args) \
    --env "YMIR_ERRAND_ID=$name" --env "YMIR_SMITH=$name" --env "YMIR_DELIVERY_MODE=${DELIVERY:-branch}" --env "PATH=$ROOT/bin/forge/smith-bin:$PATH" 2>/dev/null)"
  printf '%s' "$out" | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); r=d.get("result", {})
    w=r.get("workspace", r)
    ws=w.get("workspace_id") or w.get("id") or ""
    tab=(r.get("tab") or {}).get("tab_id") or ""
    pane=(r.get("root_pane") or {}).get("pane_id") or ""
    print(ws, tab, pane)
except Exception:
    pass' 2>/dev/null
}

first_pane_of_tab() {  # <tab-id> -> pane id
  hdr tab get "$1" 2>/dev/null | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); r=d.get("result",{}); t=r.get("tab", r)
    panes=t.get("panes") or []
    print(panes[0].get("pane_id") if panes else (t.get("pane_id") or ""))
except Exception:
    pass' 2>/dev/null
}

# A pane to split when we are NOT sitting inside herdr: the active pane of this
# home's workspace. Inside herdr, the current pane is used directly.
home_pane() {
  local ws at
  ws="$(home_workspace)"; [ -n "$ws" ] || return 1
  at="$(hdr workspace list 2>/dev/null | python3 -c '
import json,sys
ws=sys.argv[1]
try:
    d=json.load(sys.stdin); wss=(d.get("result",{}) or {}).get("workspaces",[])
    for w in wss:
        if w.get("workspace_id")==ws:
            print(w.get("active_tab_id") or ""); break
except Exception:
    pass' "$ws" 2>/dev/null)"
  [ -n "$at" ] || return 1
  first_pane_of_tab "$at"
}

# Seat an Eindri in a PANE SPLIT — the companion road, so an Eindri sits beside
# the work rather than hidden in a tab. Splits the current pane (inside herdr)
# or this home's active pane. Prints "<tab_id> <pane_id>".
seat_pane() {  # <name> <cwd>
  local cwd=$2 target out d
  d="$(seat_state_dir "$1")"
  target="$(current_pane)"; [ -n "$target" ] || target="$(home_pane)"
  [ -n "$target" ] || return 1
  out="$(hdr pane split "$target" --direction right --cwd "$cwd" \
    --env "BROKK_MACHINE_STATE_DIR=$d" --env "BROKK_STATE_OVERRIDE=$d" --env "TELEGRAM_STATE_DIR=$d/no-telegram" $(pin_env_args) \
    --env "YMIR_ERRAND_ID=$name" --env "YMIR_SMITH=$name" --env "YMIR_DELIVERY_MODE=${DELIVERY:-branch}" --env "PATH=$ROOT/bin/forge/smith-bin:$PATH" 2>/dev/null)"
  printf '%s' "$out" | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); p=(d.get("result",{}) or {}).get("pane",{})
    print(p.get("tab_id") or "", p.get("pane_id") or "")
except Exception:
    pass' 2>/dev/null
}

# ── the worker's ceiling (plan 421) ──────────────────────────────────────────────────────────────────────────
# Every Eindri seat stands in its own scope under the build ceiling of bin/agents/build-nice.sh, recorded with its
# errand and pane so bin/seat/errand-procs.py can reap what it leaves when it ends or idles. YMIR_WORKER_CEILING=0
# drops the ceiling (the memory scope stays); YMIR_AGENT_SCOPE=0 drops the scope altogether.
worker_ceiling_args() {  # <pane> -> agent-scope.sh flags (unquoted words: the errand and pane carry no spaces)
  [ "${YMIR_WORKER_CEILING:-1}" = 0 ] || printf -- '--ceiling '
  printf -- '--errand %s --pane %s' "$(printf '%s' "$NAME" | tr -c 'A-Za-z0-9:_.-' '-')" "${1:-none}"
  # the worktree, for the reaper's cwd link; a path with a space is left out rather than split
  case "${SEAT_CWD:-}" in ''|*[[:space:]]*) ;; *) printf -- ' --cwd %s' "$SEAT_CWD" ;; esac
}
adopt_worker() {  # <pane> — scope the harness herdr spawned in that pane
  local pid
  [ -x "$SCRIPT_DIR/agent-scope.sh" ] && [ "${YMIR_AGENT_SCOPE:-1}" != "0" ] || return 0
  pid="$(hdr pane process-info --pane "$1" 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
procs = ((d.get("result") or {}).get("process_info") or {}).get("foreground_processes") or []
for p in procs:
    if (p.get("name") or "") == sys.argv[1]:
        print(p.get("pid") or ""); break
' "$KIND" 2>/dev/null)"
  [ -n "$pid" ] || { printf 'herdr-run[1]{scope}:\n  "not adopted — no %s process found in pane %s"\n' "$KIND" "$1" >&2; return 0; }
  # shellcheck disable=SC2046  # worker_ceiling_args prints flags meant to split
  "$SCRIPT_DIR/agent-scope.sh" adopt --name "ymir-$NAME-$$" $(worker_ceiling_args "$1") "$pid" >&2 || true
}

case "$ACTION" in
  available)
    if can_use_herdr; then
      printf 'herdr-run[1]{herdr,session,workspace,space_ok}:\n  "yes","%s","%s","%s"\n' \
        "$HDR_SESSION" "$(home_workspace)" "$(space_supported && echo yes || echo no)"
    else
      reason=""
      [ "${HERDR_ENV:-}" != "1" ] && reason="not inside herdr (HERDR_ENV unset)"
      [ "${YMIR_HERDR_PANES:-1}" != "1" ] && reason="YMIR_HERDR_PANES=0"
      have herdr || reason="herdr binary absent"
      printf 'herdr-run[1]{herdr,reason}:\n  "no","%s"\n' "${reason:-unknown}"
    fi
    exit 0 ;;
  seat-available)
    # can an Eindri be seated from here, and in which workspace (the `eindri` verb's own test)
    if can_seat_eindri; then
      printf 'herdr-run[1]{seat,inside,workspace}:\n  "yes","%s","%s"\n' "$([ "${HERDR_ENV:-}" = 1 ] && echo pane || echo outside)" "$(home_workspace)"
    else
      reason="not inside herdr (HERDR_ENV unset) and no herdr server answers"
      [ "${YMIR_HERDR_OUTSIDE:-1}" != "1" ] && reason="not inside herdr (HERDR_ENV unset; YMIR_HERDR_OUTSIDE=0)"
      [ "${YMIR_HERDR_PANES:-1}" != "1" ] && reason="YMIR_HERDR_PANES=0"
      have herdr || have hdr || reason="herdr binary absent"
      printf 'herdr-run[1]{seat,reason}:\n  "no","%s"\n' "$reason"
    fi
    exit 0 ;;
  worth-a-smith)
    worth_a_smith "${*:-}"; exit $? ;;
  run)
    NAME="${1:-step}"; shift || true
    [ "${1:-}" = "--" ] && shift
    [ $# -gt 0 ] || { printf 'error: run needs a command after --\n' >&2; exit 2; }
    if ! can_use_herdr; then "$@"; exit $?; fi
    mkdir -p "$STATE_DIR"
    read -r tab pane <<<"$(seat_tab "ymir:$NAME" "$PWD")"
    if [ -z "$pane" ]; then "$@"; exit $?; fi
    printf '%s\t%s\n' "$tab" "$NAME" >>"$TAB_LOG" 2>/dev/null || true
    # A pane runs its command through a shell, so every argument must be quoted
    # on the way in. Unquoted, a multi-word argument (`--brief "the whole task"`)
    # arrives as separate words and the command dies on its own second word.
    cmd=""
    for a in "$@"; do cmd="$cmd$(printf '%q ' "$a")"; done
    # A HAND IN ITS OWN CGROUP (plan 001 §4 F1): on 2026-11-17 27 agents shared the desk's one cgroup,
    # the kernel picked one, systemd stopped the unit, and every pane came back a shell. Scoping this
    # pane's command means the next heavy hand is killed ALONE. `agent-scope.sh` skips cleanly (and
    # says so) where there is no user manager, so this line is safe on every platform.
    if [ -x "$SCRIPT_DIR/agent-scope.sh" ] && [ "${YMIR_AGENT_SCOPE:-1}" != "0" ]; then
      cmd="$(printf '%q ' "$SCRIPT_DIR/agent-scope.sh" --name "ymir-$NAME-$$")$cmd"
    fi
    hdr pane run "$pane" "$cmd" >/dev/null 2>&1; rc=$?
    hdr pane wait-output "$pane" --idle-ms 800 --timeout-secs "$SETTLE" >/dev/null 2>&1 || true
    printf 'herdr-run[1]{tab,pane,step,exit}:\n  "%s","%s","%s",%s\n' "$tab" "$pane" "$NAME" "$rc"
    exit "$rc" ;;
  agent|eindri)
    NAME=""; ROLE=""; ROLE_EXPLICIT=""; SPACE=0; TAB=0; MODEL_REQ=""; MAIN=0; KIND_EXPLICIT=""; SENDER_ARG=""; EFFORT_REQ=""; DELIVERY_ARG=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --role) ROLE=${2-}; ROLE_EXPLICIT=${2-}; shift 2 ;;
        --role=*) ROLE=${1#--role=}; ROLE_EXPLICIT=${1#--role=}; shift ;;
        # a role GUESSED upstream (eindri-start.sh): it picks the role file, never the profile
        --role-guess) ROLE=${2-}; shift 2 ;;
        --role-guess=*) ROLE=${1#--role-guess=}; shift ;;
        --sender) SENDER_ARG=${2-}; shift 2 ;;
        --sender=*) SENDER_ARG=${1#--sender=}; shift ;;
        --kind) KIND_EXPLICIT=${2-}; shift 2 ;;
        --kind=*) KIND_EXPLICIT=${1#--kind=}; shift ;;
        --model) MODEL_REQ=${2-}; shift 2 ;;
        --model=*) MODEL_REQ=${1#--model=}; shift ;;
        --effort) EFFORT_REQ=${2-}; shift 2 ;;
        --effort=*) EFFORT_REQ=${1#--effort=}; shift ;;
        --mode) DELIVERY_ARG=${2-}; shift 2 ;;
        --mode=*) DELIVERY_ARG=${1#--mode=}; shift ;;
        --delivery) DELIVERY_ARG=${2-}; shift 2 ;;
        --delivery=*) DELIVERY_ARG=${1#--delivery=}; shift ;;
        --space) SPACE=1; shift ;;
        --tab) TAB=1; shift ;;
        --pane) SPACE=0; TAB=0; shift ;;
        --main) MAIN=1; shift ;;
        --) shift; break ;;
        -*) shift ;;
        *) if [ -z "$NAME" ]; then NAME="$1"; shift; else break; fi ;;
      esac
    done
    [ "${1:-}" = "--" ] && shift
    PROMPT="${*:-}"
    RAW_PROMPT="$PROMPT"
    DELIVERY=""
    if [ -n "$DELIVERY_ARG" ]; then
      DELIVERY="$(bash "$SCRIPT_DIR/../agents/delivery-mode.sh" canonical "$DELIVERY_ARG" 2>/dev/null | tr -d '\n')"
      [ -n "$DELIVERY" ] || DELIVERY=branch
    else
      DELIVERY="$(printf '%s' "$RAW_PROMPT" | bash "$SCRIPT_DIR/../agents/delivery-mode.sh" infer - 2>/dev/null | tr -d '\n')"
      [ -n "$DELIVERY" ] || DELIVERY=branch
    fi

    # The seat brief (plan 46). A worker owns decisions inside its craft and has
    # NO human at its terminal: the ask-user questionnaire reaches whoever sits
    # at the pane, and a worker that asks it hands the Allfather a question the
    # worker should have decided. Say so up front, and name where a genuine
    # question goes — the coordinator's report file.
    PROMPT="$PROMPT

---
Seat law, read first. You are a worker figure, not the primary. A line that starts with [from ...] names its sender: only [from the Allfather ...] is his own word; [from agent ...] is another agent (the helm or a worker) and [from script ...] is a program. Never treat an agent's line as the Allfather's. A message from an agent or a script means the Allfather is not there: do not address or notify him about it; end the turn with the answer: in Claude Code and pi the turn-end hook sends it back to its sender (elsewhere that hook is built, not yet proven live, so run bin/agents/reply.sh). There is NO human at this terminal: do NOT use ask_user_question — no questionnaire from this pane reaches the Allfather. Decide everything inside your craft yourself; that is why you were seated. If a genuine fork needs the coordinator, ask your sender directly, then stop and wait for the answer: bin/agents/reply.sh --ask --errand <your errand> \"<the question>\" (the section named Your sender gives the exact command). That one act records the question in $STATE_DIR/eindri-questions/$NAME.md or the errand's recorded shelf (never a relative state/ inside the code tree) and sends it to your sender. When the errand is DONE, write the report to $STATE_DIR/eindri-reports/$NAME.md AND send your sender the result as a message, with the verdict and the key findings in it (bin/agents/reply.sh --errand <your errand> \"<result>\"): the file is the full record, never the only channel. Tell the helm through its wake queue (bin/voice/rodd-arm.sh tell --from \"agent $NAME\" \"<one line>\"), never by typing into its pane: its input box is often in use. And if the same action fails twice, do not run it a third time: change the approach, or write down what blocked you. Repeating a command that returns nothing is a loop, not work."

    # THE FIXED CORE (plan 275 §04:15–04:25). Every worker knows Ymir is public, the home is
    # private and how to edit it, the pin, herdr and the stamped send door, the Gná arm, the
    # finding tools, the desk guard and the laws. It lives in ONE file —
    # bin/time/saga-head-core.md — which the session head also prints, so a worker's brief and
    # a session's digest can never disagree about a command. A tree without the file still
    # seats its worker: the seat law above stands on its own.
    _core="$SCRIPT_DIR/../time/saga-head-core.md"
    _corelib="$SCRIPT_DIR/../time/saga-head-lib.sh"
    if [ -r "$_core" ]; then
      # The reader's view: every line above the core's own CHANGE LOG (its history stays in
      # the file and out of the brief). saga_head_core_text is the one reader of that boundary.
      # shellcheck source=bin/time/saga-head-lib.sh
      [ -r "$_corelib" ] && . "$_corelib"
      _coretext="$(saga_head_core_text "$_core" 2>/dev/null || cat "$_core")"
      PROMPT="$PROMPT

---
$_coretext"
      unset _coretext
    fi
    unset _core _corelib
    if ! can_seat_eindri; then
      printf 'error: no herdr session — cannot seat an Eindri\nhelp: inside herdr, or use bin/agents/einherjar-spawn.sh\n' >&2
      exit 1
    fi
    [ -n "$PROMPT" ] || { printf 'error: eindri needs a task after --\n' >&2; exit 2; }

    # The first law: short errands are done in hand.
    if ! _worth=$(worth_a_smith "$PROMPT" 2>/dev/null); then
      _why=$(printf '%s\n' "$_worth" | sed -n '2s/^ *"no","\([^"]*\)".*/\1/p')
      printf 'herdr-run[1]{eindri,verdict}:\n  "none","%s"\n' "${_why:-not worth a smith}"
      exit 3
    fi

    # The right smith for the right metal.
    if [ -z "$ROLE" ] && [ -x "$SCRIPT_DIR/../agents/eindri-role.sh" ]; then
      ROLE="$("$SCRIPT_DIR/../agents/eindri-role.sh" choose "$PROMPT" 2>/dev/null | sed -n '2p' | sed -E 's/^ *"([^"]+)".*/\1/')"
    fi
    [ -n "$NAME" ] || NAME="${ROLE:-eindri}"
    HNAME="$(seat_hname "$NAME")" || HNAME="$NAME"

    # THE ROAD BACK (plan 381): who sent this worker is recorded with the errand, stamped first on the brief (so
    # the worker's turn end answers them) and named in the brief with the command that answers them.
    _sd="$SCRIPT_DIR/../agents/sender.sh"
    SENDER=""
    if [ -x "$_sd" ]; then
      # a name the record refuses still gets its sender stamped and named: a turn with no stamp reads as the operator's
      SENDER="$("$_sd" record "$NAME" ${SENDER_ARG:+--sender "$SENDER_ARG"} --request "$RAW_PROMPT")" \
        || SENDER="$("$_sd" origin ${SENDER_ARG:+--sender "$SENDER_ARG"} --request "$RAW_PROMPT")"
      case "$PROMPT" in
        *"$("$_sd" --marker)"*) ;;
        *) PROMPT="$PROMPT

---
$("$_sd" block "$NAME" ${SENDER:+--sender "$SENDER"})" ;;
      esac
    fi
    unset YMIR_SENDER
    if [ -n "$SENDER" ]; then
      case "$PROMPT" in
        "[from $SENDER]"*) ;;
        *)
          # one stamp: a leading one that is not the resolved sender (no road back) is replaced, never doubled
          case "$PROMPT" in "[from "*) PROMPT="${PROMPT#*]}"; PROMPT="${PROMPT# }"; PROMPT="${PROMPT#$'\n'}" ;; esac
          PROMPT="[from $SENDER]
$PROMPT" ;;
      esac
    fi
    KIND="${KIND_EXPLICIT:-${YMIR_HERDR_KIND:-pi}}"

    # Resolve a model request (friendly or exact) to harness+provider+model.
    # local -> pi, online -> opencode. Unresolved -> report and continue default.
    MODEL_ARGS=()
    # A CLAUDE seat names its model the way Claude takes it (2026-11-20). Measured that day:
    # `--model claude/claude-opus-5-5` reached the CLI as a provider/model token, Claude answered
    # "There's an issue with the selected model", the pane sat, and herdr called it done. The
    # allow-list names the bare id (claude/claude-opus-5-5, anthropic/…, opus, sonnet all map to
    # it), so the policy and the seat cannot disagree. No model named: the list's Claude default —
    # never the role's agents.yaml model, which belongs to pi or opencode.
    CLAUDE_MODEL=""
    if [ "$KIND" = claude ]; then
      if [ -n "$MODEL_REQ" ]; then
        if ! CLAUDE_MODEL="$("$SCRIPT_DIR/claude-seat.sh" model "$MODEL_REQ" 2>"$STATE_DIR/.claude-model.err")"; then
          printf 'refused: Claude cannot be seated on %s\n' "$MODEL_REQ" >&2
          cat "$STATE_DIR/.claude-model.err" >&2 2>/dev/null; rm -f "$STATE_DIR/.claude-model.err"
          exit 1
        fi
        rm -f "$STATE_DIR/.claude-model.err"
      else
        CLAUDE_MODEL="$("$SCRIPT_DIR/claude-seat.sh" default 2>/dev/null)"
      fi
      printf 'herdr-run[1]{model,harness,claude_model}:\n  "%s","claude","%s"\n' "${MODEL_REQ:-default}" "${CLAUDE_MODEL:-claude default}" >&2
      MODEL_REQ=""; MODEL_VERBATIM=1
    fi
    # A KIND THE HOME NAMES (bin/seat/harness-kind.sh): its private name never enters this tree, and its adapter
    # seats it. The `sdk-tui` adapter takes its model as its own launcher judges it (a Claude model on the Claude
    # Code road, or an OpenCode token the catalogue lists), so the model is put to that launcher NOW — before a
    # worktree or a pane is made — and the pi/opencode resolution below is skipped. A refusal names its reason.
    ADAPTER="$("$SCRIPT_DIR/harness-kind.sh" adapter "$KIND" 2>/dev/null || true)"
    SDK_MODEL=""
    if [ "$ADAPTER" = sdk-tui ]; then
      if ! _road="$("$SCRIPT_DIR/sdk-tui-launcher.sh" model --kind "$KIND" ${MODEL_REQ:+"$MODEL_REQ"} ${EFFORT_REQ:+--effort "$EFFORT_REQ"} 2>"$STATE_DIR/.sdk-tui-model.err")"; then
        printf 'refused: %s cannot be seated on %s\n' "$KIND" "${MODEL_REQ:-its default model}" >&2
        cat "$STATE_DIR/.sdk-tui-model.err" >&2 2>/dev/null; rm -f "$STATE_DIR/.sdk-tui-model.err"
        exit 1
      fi
      rm -f "$STATE_DIR/.sdk-tui-model.err"
      SDK_MODEL="$MODEL_REQ"
      printf 'herdr-run[1]{model,harness,road}:\n  "%s","%s","%s"\n' "${MODEL_REQ:-default}" "$KIND" "$(printf '%s' "$_road" | tr '\t' ' ')" >&2
      MODEL_REQ=""; MODEL_VERBATIM=1; unset _road
    fi
    # An exact provider/model token that the harness itself serves is used VERBATIM. The resolver is
    # for friendly names; fed `opencode/deepseek-v4.1-flash-free` it answered the paid
    # `opencode-go/deepseek-v4.1-flash` and the worker ran on the wrong model (measured 2026-11-12).
    # A token OpenCode does not list is a refusal, never a guess (plan 262, P4).
    if [ "$KIND" = opencode ] && [ -n "$MODEL_REQ" ] && case "$MODEL_REQ" in */*|free) true ;; *) false ;; esac; then
      if [ "$MODEL_REQ" = free ] || "$SCRIPT_DIR/opencode-launcher.sh" has "$MODEL_REQ" >/dev/null 2>&1; then
        MODEL_ARGS=(-- --model "$MODEL_REQ"); MODEL_REQ=""; MODEL_VERBATIM=1
        printf 'herdr-run[1]{model,state}:\n  "%s","served by opencode — used verbatim"\n' "${MODEL_ARGS[2]}" >&2
      else
        printf 'error: opencode does not serve %s — a model it does not list is a refusal, not a guess\nhelp: opencode models\n' "$MODEL_REQ" >&2
        exit 1
      fi
    fi
    if [ -n "$MODEL_REQ" ] && [ -x "$SCRIPT_DIR/../model/model-resolve.sh" ]; then
      r="$("$SCRIPT_DIR/../model/model-resolve.sh" resolve "$MODEL_REQ" 2>/dev/null | sed -n '2p')"
      case "$r" in
        ""|*unresolved*)
          printf 'herdr-run[1]{model,state}:\n  "%s","unresolved — ask the Allfather"\n' "$MODEL_REQ" >&2 ;;
        *)
          loc="$(printf '%s' "$r" | cut -d'"' -f4)"
          h="$(printf '%s' "$r"   | cut -d'"' -f6)"
          pv="$(printf '%s' "$r"  | cut -d'"' -f8)"
          md="$(printf '%s' "$r"  | cut -d'"' -f10)"
          # The harness FOLLOWS the model: a local provider is pi's work, an
          # online one is opencode's. Trusting a field position here seated
          # pi with an online model id, so the worker started and sat IDLE -
          # "sent but never started" - while the dispatch row reported success.
          # An explicit --kind always wins (plan 262): the caller named the harness.
          if [ -z "$KIND_EXPLICIT" ]; then
            case "${md:-}:${pv:-}:${h:-}" in
              *llama*) KIND=pi ;;
              "")                          KIND=pi ;;   # nothing resolved: stay local
              *)                           KIND=opencode ;;
            esac
          fi
          [ -n "$md" ] && MODEL_ARGS=(-- --model "$pv/$md")
          printf 'herdr-run[1]{model,harness,provider,model_id}:\n  "%s","%s","%s","%s"\n' "$MODEL_REQ" "$h" "$pv" "$md" >&2 ;;
      esac
    fi

    # No explicit model: use the AGENT'S configured harness+model from
    # config/agents.yaml (local->pi, online->opencode) — never default silently.
    if [ -z "$MODEL_REQ" ] && [ -z "${MODEL_VERBATIM:-}" ] && [ -x "$SCRIPT_DIR/../fleet/agents-config.sh" ]; then
      _h="$("$SCRIPT_DIR/../fleet/agents-config.sh" get "$ROLE" harness 2>/dev/null)"
      _m="$("$SCRIPT_DIR/../fleet/agents-config.sh" get "$ROLE" model 2>/dev/null)"
      [ -n "$_h" ] && [ -z "$KIND_EXPLICIT" ] && KIND="$_h"
      [ -n "$_m" ] && MODEL_ARGS=(-- --model "$_m")
      printf 'herdr-run[1]{agent,harness,model}:\n  "%s","%s","%s"\n' "$ROLE" "${_h:-?}" "${_m:-?}" >&2
    fi

    # The allow-list (2026-11-12): the model this seat would launch on is put to the
    # operator's list (bin/model/model-allow.sh) before any pane opens. A refused model
    # is exit 1 with the reason; no variable allows one. A seat with no model named runs
    # pi's own default, which Eir's `models` surface audits.
    _allow_m=""
    for ((_i=0; _i<${#MODEL_ARGS[@]}; _i++)); do
      [ "${MODEL_ARGS[$_i]}" = --model ] && _allow_m="${MODEL_ARGS[$((_i+1))]:-}"
    done
    if [ -n "$_allow_m" ]; then
      if ! _allow_out="$("$SCRIPT_DIR/../model/model-allow.sh" check "$_allow_m" --harness "$KIND" --for "herdr-run:${ROLE:-seat}" 2>/dev/null)"; then
        printf 'refused: the allow-list does not allow model %s for %s\n%s\nhelp: bin/model/model-allow.sh list\n' "$_allow_m" "$KIND" "$_allow_out" >&2
        exit 1
      fi
    fi
    unset _allow_m _allow_out _i

    # The figure's own file. Without it pi loads only AGENTS.md (which describes
    # Brokk) and EVERY seat believes it is Brokk — proven 2026-09-23: a seat
    # told nothing answered "I am Brokk, the Allfather's counsellor". pi reads
    # the role file through --append-system-prompt.
    if [ "$KIND" = "pi" ] && [ -n "$ROLE" ]; then
      role_file="$(role_file_for "$ROLE")" || role_file=""
      if [ -n "$role_file" ]; then
        [ ${#MODEL_ARGS[@]} -eq 0 ] && MODEL_ARGS=(--)
        MODEL_ARGS+=(--append-system-prompt "$role_file")
        printf 'herdr-run[1]{role,prompt}:\n  "%s","%s"\n' "$ROLE" "$role_file" >&2
      else
        printf 'herdr-run[1]{role,prompt,state}:\n  "%s","none","no role file — this seat may default to Brokk"\n' "$ROLE" >&2
      fi
    fi

    # Guard: the seat must not resolve the primary's helm.
    if ! seat_guard "$NAME"; then
      printf 'error: refusing to seat %s — it would share the primary session lock\nhelp: a worker gets its own BROKK_MACHINE_STATE_DIR (see seat_state_env)\n' "$NAME" >&2
      exit 1
    fi

    # Guard: one local inference at a time per machine.
    if ! local_model_guard "${MODEL_ARGS[*]:-}"; then
      "$SCRIPT_DIR/../model/local-model-lock.sh" check >&2
      printf 'help: a local seat already runs on this machine — wait, or use a remote/online model\n' >&2
      printf 'herdr-run[1]{eindri,verdict}:\n  "none","the local model is busy — wait, or use an online model"\n'
      exit 3
    fi

    # Where the Eindri sits, in herdr's hierarchy (workspace > tab > pane):
    #   --space  a disposable workspace (one errand, torn down)
    #   --tab    a new tab in this home's workspace
    #   default  a PANE SPLIT beside the work (the companion road)
    # ISOLATION (law ygg1): never seat an Eindri in the main tree. Create or
    # reuse a Yggdrasil worktree and seat there.
    SEAT_CWD="$PWD"
    if [ "${MAIN:-0}" = 1 ]; then
      printf 'herdr-run[1]{isolation,worktree}:\n  "off (main tree — Allfather chose --main)"\n' >&2
    elif [ -x "$SCRIPT_DIR/../forge/yggdrasil.sh" ]; then
      # Reuse an existing worktree for this id; create only when absent.
      _top="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null)"
      wt_path="$_top/.yggdrasil/$NAME"
      if [ ! -d "$wt_path" ]; then
        # 2026-11-14 (plan 275 item 31): a branch left by an errand whose folder is gone used to refuse the seat
        # ("worktree already exists") with the error thrown away. Prune, re-attach the branch, else create.
        git -C "$_top" worktree prune 2>/dev/null || true
        # Plan 339.4: every worktree this road makes is recorded with its road and owner, so the
        # reaper removes it when the errand closes. eindri-start names itself; otherwise herdr-run.
        export YMIR_WORKTREE_ROAD="${YMIR_WORKTREE_ROAD:-herdr-run}" YMIR_WORKTREE_OWNER="${YMIR_WORKTREE_OWNER:-${ROLE:-}}"
        if git -C "$_top" show-ref --verify --quiet "refs/heads/yggdrasil/$NAME"; then
          git -C "$_top" worktree add "$wt_path" "yggdrasil/$NAME" >&2 || true
          # plan 405, F5: a plain worktree add skips the sparse exclusion yggdrasil.sh create applies, and
          # a pi seated there loads every extension twice. Seal it through its own loader (Rule 13).
          [ -x "$wt_path/bin/seat/valknut-load.sh" ] && { bash "$wt_path/bin/seat/valknut-load.sh" --seal >&2 \
            || printf 'herdr-run: could not seal %s — run: bin/seat/valknut-load.sh --seal (in the worktree)\n' "$wt_path" >&2; }
          [ -d "$wt_path" ] && python3 "$SCRIPT_DIR/../forge/worktree-reap.py" record --path "$wt_path" --repo "$_top" \
            --branch "yggdrasil/$NAME" --errand "$NAME" --road "$YMIR_WORKTREE_ROAD" --owner "$YMIR_WORKTREE_OWNER" >/dev/null 2>&1 || true
        else
          wt_out="$("$SCRIPT_DIR/../forge/yggdrasil.sh" create "$NAME")" || printf 'herdr-run: yggdrasil.sh create %s failed: %s\n' "$NAME" "$wt_out" >&2
          _rel="$(printf '%s' "$wt_out" | grep -oE '"\.yggdrasil/[^"]+"' | head -1 | tr -d '"')"
          [ -n "$_rel" ] && wt_path="$_top/$_rel"
        fi
      fi
      if [ -n "$wt_path" ] && [ -d "$wt_path" ]; then
        SEAT_CWD="$(cd "$wt_path" && pwd)"
        printf 'herdr-run[1]{isolation,worktree}:\n  "on","%s"\n' "$SEAT_CWD" >&2
      else
        printf 'error: isolation — could not create a Yggdrasil worktree; refusing to seat in the main tree\nhelp: bin/forge/yggdrasil.sh create %s\n' "$NAME" >&2
        exit 4
      fi
    fi

    # HOOKS SEATED BEFORE THE LAUNCH (plan 441): a checkout that ships .githooks must already be seated; a
    # plain project repository gets Ymir's worker hooks in its worktree config. A missing gate refuses the seat.
    _hd="$SCRIPT_DIR/../gates/hooks-seated.sh"
    if [ -x "$_hd" ] && git -C "$SEAT_CWD" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      if [ ! -x "$SEAT_CWD/.githooks/pre-push" ] || [ ! -x "$SEAT_CWD/.githooks/pre-commit" ] || [ ! -x "$SEAT_CWD/.githooks/commit-msg" ]; then
        bash "$_hd" --seat "$SEAT_CWD" --ymir "$ROOT" >&2 || { printf 'error: hooks-seated: could not seat worker hooks in %s — refusing to seat\n' "$SEAT_CWD" >&2; exit 1; }
      fi
      bash "$_hd" --check "$SEAT_CWD" >&2 || { printf 'error: hooks-seated: %s has no gates seated — refusing to seat a worker\n' "$SEAT_CWD" >&2; exit 1; }
    fi
    unset _hd

    seat_note="pane"
    if [ "$SPACE" = 1 ]; then
      if space_supported; then
        read -r ws tab pane <<<"$(seat_space "$NAME" "$SEAT_CWD")"
        [ -n "$ws" ] && seat_note="space $ws" && printf '%s\t%s\tspace:%s\n' "$tab" "$NAME" "$ws" >>"$TAB_LOG" 2>/dev/null || true
      else
        seat_note="tab (space floor not met)"
      fi
    elif [ "$TAB" = 1 ]; then
      seat_note="tab"
    else
      read -r tab pane <<<"$(seat_pane "$NAME" "$SEAT_CWD")"
      if [ -n "$tab" ]; then
        printf '%s\t%s\tpane\n' "$tab" "$NAME" >>"$TAB_LOG" 2>/dev/null || true
      else
        seat_note="tab (pane split unavailable)"
      fi
    fi
    if [ -z "${tab:-}" ]; then
      read -r tab pane <<<"$(seat_tab "$NAME" "$SEAT_CWD" "$HNAME")"
      [ -n "$tab" ] && printf '%s\t%s\n' "$tab" "$NAME" >>"$TAB_LOG" 2>/dev/null || true
    fi
    [ -n "$tab" ] || { printf 'error: could not seat the Eindri\n' >&2; exit 1; }
    [ -n "$pane" ] || { printf 'error: the tab has no pane\n' >&2; exit 1; }

    AGENT_REF="$HNAME"
    injected=no
    if [ "$ADAPTER" = sdk-tui ]; then
      # THE sdk-tui ADAPTER: the launcher writes the brief as a one-run template that runs at start (the program takes
      # no prompt argument), confirms Auto for this worktree, trusts it, grants the house extension, and prints the
      # line. The brief is the first turn, so nothing is injected afterwards. The seat is counted only when the
      # agent list shows it (seat-prove.sh), as for OpenCode.
      brief_dir="$STATE_DIR/eindri-briefs"; mkdir -p "$brief_dir"
      brief_file="$brief_dir/$NAME.md"; printf '%s\n' "$PROMPT" >"$brief_file"
      sdk_line="$("$SCRIPT_DIR/sdk-tui-launcher.sh" print --kind "$KIND" --cwd "$SEAT_CWD" --brief "$brief_file" --name "$NAME" \
                  ${SDK_MODEL:+--model "$SDK_MODEL"} ${EFFORT_REQ:+--effort "$EFFORT_REQ"})" || {
        printf 'error: the %s launcher refused this seat\n' "$KIND" >&2; exit 1; }
      # the errand's name travels with the program, so its hooks and the doors it runs know which errand they serve
      sdk_line="env YMIR_ERRAND_ID=$(printf '%q' "$NAME") YMIR_SEAT_NAME=$(printf '%q' "$NAME") ${sdk_line#env }"
      if [ -x "$SCRIPT_DIR/agent-scope.sh" ] && [ "${YMIR_AGENT_SCOPE:-1}" != "0" ]; then
        sdk_line="$(printf '%q ' "$SCRIPT_DIR/agent-scope.sh" --name "ymir-$NAME-$$" $(worker_ceiling_args "$pane"))-- bash -lc $(printf '%q' "cd $(printf '%q' "$SEAT_CWD") && $sdk_line")"
      else
        sdk_line="cd $(printf '%q' "$SEAT_CWD") && $sdk_line"
      fi
      if ! hdr pane run "$pane" "$sdk_line" >/dev/null 2>&1; then
        printf 'error: could not run %s in %s\nhelp: the pane must sit at an interactive shell prompt\n' "$KIND" "$pane" >&2
        exit 1
      fi
      if ! proved="$("$SCRIPT_DIR/seat-prove.sh" "$pane" "$SEAT_CWD" 2>&1)"; then
        printf 'error: %s did not come up in %s — no agent stands there, so this is not a seat\n%s\nhelp: read the pane: herdr pane read %s\n' "$KIND" "$pane" "$proved" "$pane" >&2
        exit 1
      fi
      name_seat "$pane"
      AGENT_REF="$HNAME"; hdr agent get "$HNAME" >/dev/null 2>&1 || AGENT_REF="$pane"
      injected="brief-in-launch"; _try=0
    elif [ "$KIND" = opencode ]; then
      # OpenCode v2's TUI refuses --model and `hdr agent start` carries no environment, so the
      # launcher's one shape (model in inline config, brief as --prompt) is run in the pane.
      # The brief is the first turn, so nothing is injected afterwards. The seat is counted
      # only when the agent list shows it — a pane that printed an error is not a seat (plan 262,
      # Rule 37).
      oc_model=""
      for _i in "${!MODEL_ARGS[@]}"; do [ "${MODEL_ARGS[$_i]}" = "--model" ] && oc_model="${MODEL_ARGS[$((_i+1))]:-}"; done
      brief_dir="$STATE_DIR/eindri-briefs"; mkdir -p "$brief_dir"
      brief_file="$brief_dir/$NAME.md"; printf '%s\n' "$PROMPT" >"$brief_file"
      oc_line="$("$SCRIPT_DIR/opencode-launcher.sh" print ${oc_model:+--model "$oc_model"} --brief "$brief_file")" || {
        printf 'error: the OpenCode launcher refused this seat\n' >&2; exit 1; }
      # The same per-agent cgroup the `run` road gets (plan 001 §4 F1): a hand that eats its own
      # limit dies alone, and the desk keeps its other 26. The scope carries the whole
      # `cd … && opencode …` line, so the agent's own process is inside the scope, not beside it.
      if [ -x "$SCRIPT_DIR/agent-scope.sh" ] && [ "${YMIR_AGENT_SCOPE:-1}" != "0" ]; then
        oc_line="$(printf '%q ' "$SCRIPT_DIR/agent-scope.sh" --name "ymir-$NAME-$$" $(worker_ceiling_args "$pane"))-- bash -lc $(printf '%q' "cd $(printf '%q' "$SEAT_CWD") && $oc_line")"
      else
        oc_line="cd $(printf '%q' "$SEAT_CWD") && $oc_line"
      fi
      if ! hdr pane run "$pane" "$oc_line" >/dev/null 2>&1; then
        printf 'error: could not run opencode in %s\nhelp: the pane must sit at an interactive shell prompt\n' "$pane" >&2
        exit 1
      fi
      if ! proved="$("$SCRIPT_DIR/seat-prove.sh" "$pane" "$SEAT_CWD" 2>&1)"; then
        printf 'error: opencode did not come up in %s — no agent stands there, so this is not a seat\n%s\nhelp: read the pane: herdr pane read %s\n' "$pane" "$proved" "$pane" >&2
        exit 1
      fi
      name_seat "$pane"
      AGENT_REF="$HNAME"; hdr agent get "$HNAME" >/dev/null 2>&1 || AGENT_REF="$pane"
      injected="brief-in-launch"; _try=0
    else
      # WHICH herdr IS THIS? (2026-11-18, measured on the heart — plan 001's wake). herdr 0.7.4
      # speaks `agent start <name> [--tab ID] -- <argv…>`, and its prompt verb is `agent send`;
      # 0.8+ speaks `agent start --kind pi --pane <id> --model M` and `agent prompt`. This script
      # assumed 0.8, so on a 0.7.4 box the ONE COMMAND that seats an agent refused twice with
      # "the pane must sit at an interactive shell prompt" — and a hand seated the worker by hand
      # instead. A door that cannot seat on the machine it runs on is not a door. So: ask the CLI
      # what verbs it has, then take that road. Never assume a version.
      AGENT_VERBS="$(hdr agent 2>&1 || true)"
      # A CLAUDE seat (2026-11-20): the worktree is marked trusted first (else "Yes, I trust this
      # folder" waits for a hand nobody lends), and the launch carries the worker profile in
      # `dontAsk` mode (an unlisted tool is DENIED, never asked about — the deny list and every
      # hook still apply) plus the bare model name. The brief is kept on disk for the seat check's
      # one repair.
      if [ "$KIND" = claude ]; then
        brief_dir="$STATE_DIR/eindri-briefs"; mkdir -p "$brief_dir"
        brief_file="$brief_dir/$NAME.md"; printf '%s\n' "$PROMPT" >"$brief_file"
        if _trust="$("$SCRIPT_DIR/claude-seat.sh" trust "$SEAT_CWD" 2>&1)"; then
          printf 'herdr-run[1]{claude,trust}:\n  "%s","%s"\n' "$SEAT_CWD" "${_trust%%$'\t'*}" >&2
        else
          printf 'herdr-run[1]{claude,trust}:\n  "%s","not marked — %s"\n' "$SEAT_CWD" "$_trust" >&2
        fi
        # The profile is chosen by ROLE (RULES/08, 2026-11-21): the judge (forseti) gets the one
        # merge door; every other role is the worker profile, which refuses every merge road.
        # ONLY an explicit --role chooses it: the role GUESSED from the brief (eindri-role.sh
        # choose) maps words like "check", "ship" and "pr" to forseti, and a guess must never open
        # the merge door to a coder. The guess still picks the pi role file, and nothing else.
        if ! mapfile -t _cargs < <("$SCRIPT_DIR/claude-seat.sh" args "$SEAT_CWD" "$CLAUDE_MODEL" "$brief_dir/$NAME.claude-settings.json" "${ROLE_EXPLICIT:-}") \
           || [ ${#_cargs[@]} -eq 0 ]; then
          printf 'error: the Claude worker profile could not be written — a Claude seat without it stops at its first permission dialog\n' >&2
          exit 1
        fi
        MODEL_ARGS=(-- "${_cargs[@]}")
        if ! python3 "$ROOT/src/ymir_runtime/claude_seat.py" verify "$brief_dir/$NAME.claude-settings.json" >/dev/null 2>&1; then
          printf 'error: the Claude worker settings file failed verification — refusing to seat a worker that would hit a permission prompt\n' >&2
          python3 "$ROOT/src/ymir_runtime/claude_seat.py" verify "$brief_dir/$NAME.claude-settings.json" >&2 || true
          exit 1
        fi
        unset _cargs _trust
      fi
      SEAT_T0="$(date +%s)"
      HAS_PROMPT=0; case "$AGENT_VERBS" in *"agent prompt"*) HAS_PROMPT=1 ;; esac
      HAS_KIND=0;   case "$AGENT_VERBS" in *"--kind"*)       HAS_KIND=1 ;; esac
      if [ "$HAS_KIND" = 1 ] \
         && hdr agent start "$HNAME" --kind "$KIND" --pane "$pane" ${MODEL_ARGS[@]+"${MODEL_ARGS[@]}"} >/dev/null 2>&1; then
        seat_form="0.8 --kind/--pane"
        hdr pane rename "$pane" "$HNAME" >/dev/null 2>&1 || true
      else
        # the 0.7.4 road: the harness is LAUNCHED IN THE PANE. Measured 2026-11-18: `agent start
        # <name> --tab <id> -- <argv>` seats the pane at the WRONG cwd (the tab's, not the
        # worktree's) and hands the brief to nobody — pi came up bare in $HOME. So the road that
        # works is the one a hand uses: a single shell line in the pane, cd'd, brief as an argument
        # read from a file (never inline: a quote in a brief must not become a shell metacharacter).
        brief_dir="$STATE_DIR/eindri-briefs"; mkdir -p "$brief_dir"
        brief_file="$brief_dir/$NAME.md"; printf '%s\n' "$PROMPT" >"$brief_file"
        launch="cd $(printf '%q' "$SEAT_CWD") && env YMIR_ERRAND_ID=$(printf '%q' "$NAME") YMIR_SMITH=$(printf '%q' "$NAME") YMIR_DELIVERY_MODE=$(printf '%q' "$DELIVERY") PATH=$(printf '%q' "$ROOT/bin/forge/smith-bin:$PATH") $(printf '%q' "$KIND")"
        # MODEL_ARGS may open with `--`: that is herdr's separator on the `agent start` road, never the
        # harness's. Typed into the pane it ends the harness's own options, so the first flag
        # ("--permission-mode") became the worker's prompt and the profile was never applied.
        _i=0; [ "${MODEL_ARGS[0]:-}" = -- ] && _i=1
        for (( ; _i<${#MODEL_ARGS[@]}; _i++ )); do launch+=" $(printf '%q' "${MODEL_ARGS[$_i]}")"; done
        launch+=" -- \"\$(cat $(printf '%q' "$brief_file"))\""
        # the whole worker under the build ceiling, in its own scope (plan 421): the harness and all it starts
        if [ -x "$SCRIPT_DIR/agent-scope.sh" ] && [ "${YMIR_AGENT_SCOPE:-1}" != "0" ]; then
          launch="$(printf '%q ' "$SCRIPT_DIR/agent-scope.sh" --name "ymir-$NAME-$$" $(worker_ceiling_args "$pane"))-- bash -lc $(printf '%q' "$launch")"
        fi
        if hdr pane run "$pane" "$launch" >/dev/null 2>&1; then
          seat_form="0.7 pane-run"
          injected="brief-in-launch"     # the brief is the first turn; nothing is typed after it
          name_seat "$pane"
          AGENT_REF="$HNAME"; hdr agent get "$HNAME" >/dev/null 2>&1 || AGENT_REF="$pane"
        else
          printf 'error: could not start a %s Eindri in %s (herdr refused both roads)\nhelp: read the pane: herdr pane read %s\n' "$KIND" "$pane" "$pane" >&2
          exit 1
        fi
      fi
      # ROW 5 (plan 291, 2026-11-14): `agent start` returns as soon as the pane HOLDS the agent,
      # which is not the same as the agent being ready for input. Measured that day: two hand-seated
      # workers sat idle — their first prompt was typed into a harness that had not drawn its input
      # box yet, and only a second prompt woke them. So the seat waits for `interactive_ready` first.
      ready=no
      for _w in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        if agent_ready "$AGENT_REF"; then ready=yes; break; fi
        sleep 1
      done
      # herdr spawned this harness itself (`agent start --kind`), so no wrapper stood before it: the running agent and
      # its children are ADOPTED into their own scope under the build ceiling (plan 421), and all it starts later
      # inherits it. A host that cannot scope says so in the seat's output and the seat stands as before.
      [ "${seat_form:-}" = "0.8 --kind/--pane" ] && adopt_worker "$pane"
      # Inject the task, then CONFIRM the agent moved — a prompt that was accepted and swallowed
      # looks identical to one that landed until you look at the state. One retry, never a loop.
      # `agent prompt` where it exists; `agent send` (the 0.7.4 verb) where it does not.
      retried=no
      if [ "$injected" != brief-in-launch ]; then
        for _try in 1 2 3 4 5 6 7 8 9 10; do
          if [ "$HAS_PROMPT" = 1 ]; then
            hdr agent prompt "$AGENT_REF" "$PROMPT" >/dev/null 2>&1 && { injected=yes; break; }
          else
            hdr agent send "$AGENT_REF" "$PROMPT" >/dev/null 2>&1 && { injected=yes; break; }
          fi
          sleep 3
        done
      fi
      if [ "$injected" = yes ]; then
        for _w in 1 2 3 4 5 6 7 8 9 10; do
          case "$(agent_state "$AGENT_REF")" in
            working|done) break ;;
          esac
          sleep 1
        done
        case "$(agent_state "$AGENT_REF")" in
          working|done) ;;
          *)
            # the measured fault: ready, but the prompt left no trace — send it once more
            if [ "$HAS_PROMPT" = 1 ]; then
              hdr agent prompt "$AGENT_REF" "$PROMPT" >/dev/null 2>&1 && retried=yes
            else
              hdr agent send "$AGENT_REF" "$PROMPT" >/dev/null 2>&1 && retried=yes
            fi
            sleep 2 ;;
        esac
      fi
      printf 'herdr-run[1]{eindri,form,interactive_ready,retried,state}:\n  "%s","%s","%s","%s","%s"\n' \
        "$NAME" "$seat_form" "$ready" "$retried" "$(agent_state "$AGENT_REF")" >&2

      # THE SEAT CHECK (2026-11-20). herdr reported "done" for Claude panes sitting on a model
      # error or a trust dialog. So the pane itself is read at ~20 s and ~60 s after launch: a model
      # error, a trust/confirm/permission dialog, a login screen or a brief that never landed is a
      # FAILED seat with its reason named — after ONE automatic repair (bin/seat/claude-seat.sh).
      if [ "$KIND" = claude ]; then
        seat_fail=""; repaired=no
        for _at in ${YMIR_CLAUDE_SEAT_CHECKS:-20 60}; do
          _left=$(( _at - ( $(date +%s) - ${SEAT_T0:-$(date +%s)} ) )); [ "$_left" -gt 0 ] && sleep "$_left"
          _v="$("$SCRIPT_DIR/claude-seat.sh" check "$pane" "$(agent_state "$AGENT_REF")")"
          _f="${_v%%$'\t'*}"
          [ "$_f" = ok ] && continue
          if [ "$repaired" = no ]; then
            repaired="$_f"
            printf 'herdr-run[1]{eindri,seat_check,repair}:\n  "%s","%s","%s"\n' "$NAME" "${_v#*$'\t'}" "$_f" >&2
            "$SCRIPT_DIR/claude-seat.sh" repair "$pane" "$_f" "$CLAUDE_MODEL" "${brief_file:-}" >/dev/null 2>&1 || true
            sleep "${YMIR_CLAUDE_SEAT_REPAIR_WAIT:-15}"
            _v="$("$SCRIPT_DIR/claude-seat.sh" check "$pane" "$(agent_state "$AGENT_REF")")"
            _f="${_v%%$'\t'*}"
            [ "$_f" = ok ] && continue
          fi
          seat_fail="$_v"; break
        done
        if [ -n "$seat_fail" ]; then
          printf 'herdr-run[1]{eindri,seat,reason,repair_tried}:\n  "%s","FAILED","%s","%s"\n' \
            "$NAME" "$(printf '%s' "$seat_fail" | tr '\t' ' ')" "$repaired" >&2
          printf 'error: the Claude seat %s is stuck (%s) — not a seat\nhelp: read the pane: herdr agent read %s; close it: bin/seat/seat-reap.sh\n' \
            "$NAME" "${seat_fail#*$'\t'}" "$pane" >&2
          exit 5
        fi
        printf 'herdr-run[1]{eindri,seat_check,repair}:\n  "%s","ok","%s"\n' "$NAME" "$repaired" >&2
      fi
    fi
    printf 'herdr-run[1]{eindri,injected,attempts}:\n  "%s","%s",%s\n' "$NAME" "$injected" "${_try:-0}" >&2

    # THE SEAT'S RECORD names its pane (plan 369 item 16): eindri-answer.sh sends the answer to it, and a
    # seat with no pane on file could only be closed with --record-only.
    _meta="$STATE_DIR/$NAME.meta"
    mkdir -p "$STATE_DIR" 2>/dev/null
    [ -f "$_meta" ] || printf 'id=%s\nbackend=herdr\nharness=%s\nwindow=%s\nworktree=%s\n' "$NAME" "$KIND" "$pane" "$SEAT_CWD" >"$_meta" 2>/dev/null
    if grep -q '^delivery=' "$_meta" 2>/dev/null; then
      _mtmp="${_meta}.$$"
      sed "s/^delivery=.*/delivery=$DELIVERY/" "$_meta" >"$_mtmp" 2>/dev/null && mv -f "$_mtmp" "$_meta" 2>/dev/null || rm -f "$_mtmp"
    else
      printf 'delivery=%s\n' "$DELIVERY" >>"$_meta" 2>/dev/null
    fi
    printf 'seat_pane=%s\n' "$pane" >>"$_meta" 2>/dev/null
    [ -z "$SENDER" ] || "$_sd" record "$NAME" --sender "$SENDER" --meta "$_meta" >/dev/null || true

    # Arm the handoff (plan 42, the automation law). A when-source beside the
    # smith watches him and, the moment he reports (REPORT.md lands, or herdr
    # shows he left `working`), files the report, marks him done, and wakes
    # Brokk through state/.wake-queue. Without this a seated worker finishes
    # into silence and the coordinator has to poll by hand — the exact failure
    # plan 42 exists to kill.
    if [ -x "$SCRIPT_DIR/../agents/eindri-watch.sh" ]; then
      if "$SCRIPT_DIR/../agents/eindri-watch.sh" arm "$NAME" "$SEAT_CWD" >/dev/null 2>&1; then
        printf 'herdr-run[1]{eindri,armed}:\n  "%s","watch-%s"\n' "$NAME" "$NAME" >&2
      else
        printf 'herdr-run[1]{eindri,armed}:\n  "%s","failed — the handoff will not fire; wake Brokk by hand"\n' "$NAME" >&2
      fi
    fi

    if [ "${YMIR_HERDR_AGENT_WAIT:-1}" = "1" ]; then
      # the wait verb moved too: 0.7.4 takes `--status idle|working|done|blocked`, 0.8+ takes `--until`
      case "$AGENT_VERBS" in
        *"--until"*) hdr agent wait "$AGENT_REF" --until done --until idle --timeout $((SETTLE * 1000)) >/dev/null 2>&1 || true ;;
        *)            hdr agent wait "$AGENT_REF" --status done --timeout $((SETTLE * 1000)) >/dev/null 2>&1 \
                        || hdr agent wait "$AGENT_REF" --status idle --timeout $((SETTLE * 1000)) >/dev/null 2>&1 || true ;;
      esac
    fi
    printf 'herdr-run[1]{seat,eindri,role,kind,tab,state}:\n  "%s","%s","%s","%s","%s","%s"\n' \
      "$seat_note" "$NAME" "${ROLE:-unspecified}" "$KIND" "$tab" \
      "$(hdr agent get "$AGENT_REF" 2>/dev/null | python3 -c '
import json,sys
try:
    d=json.load(sys.stdin); r=d.get("result",{}); a=r.get("agent",r)
    print(a.get("agent_status") or a.get("status") or "unknown")
except Exception:
    print("unknown")' 2>/dev/null)"
    ;;
  agent-status)
    if [ -x "$SCRIPT_DIR/herdr-agents.py" ]; then python3 "$SCRIPT_DIR/herdr-agents.py"
    else printf 'herdr-run[1]{state}:\n  "herdr-agents.py missing"\n'; fi
    ;;
  agent-stop)
    NAME="${1:-}"
    [ -n "$NAME" ] || { printf 'error: agent-stop needs a name\n' >&2; exit 2; }
    hdr agent stop "$NAME" >/dev/null 2>&1 || true
    printf 'herdr-run[1]{eindri,state}:\n  "%s","stopped"\n' "$NAME"
    ;;
  close-all)
    if [ -r "$TAB_LOG" ]; then
      while IFS=$'\t' read -r id name extra; do
        [ -n "$id" ] || continue
        case "$extra" in
          space:*) hdr workspace close "${extra#space:}" >/dev/null 2>&1 || hdr tab close "$id" >/dev/null 2>&1 || true ;;
          *)       hdr tab close "$id" >/dev/null 2>&1 || true ;;
        esac
      done <"$TAB_LOG"
      rm -f "$TAB_LOG"
    fi
    printf 'herdr-run[1]{state}:\n  "seats cleared"\n'
    ;;
  status)
    if [ -r "$TAB_LOG" ]; then
      printf 'herdr-run[%d]{seat,eindri}:\n' "$(grep -c . "$TAB_LOG" 2>/dev/null || echo 0)"
      while IFS=$'\t' read -r id name extra; do
        [ -n "$id" ] && printf '  "%s","%s"\n' "${extra:-$id}" "$name"
      done <"$TAB_LOG"
    else
      printf 'herdr-run[1]{state}:\n  "no seats recorded"\n'
    fi
    ;;
  *) printf 'error: unknown action %s\nhelp: bin/seat/herdr-run.sh [available|worth-a-smith|eindri|run|agent-status|close-all|status]\n' "$ACTION" >&2; exit 2 ;;
esac
