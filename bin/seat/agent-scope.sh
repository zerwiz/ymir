#!/usr/bin/env bash
# agent-scope.sh — every errand's hand stands in its own cgroup, so a kill is LOCAL.
#
# Why (plan 001 §4 F1, measured 2026-11-17): 27 agents lived in ONE cgroup — the desk's. The kernel
# picked one `opencode`, systemd answered by stopping the unit, and every pane came back a shell. A
# ceiling on the desk bounds the pot; a SCOPE per agent makes the death small. With this door in the
# launch path, a hand that eats its own limit is killed alone and the desk still answers.
#
# The limits are the machine's, sized from `free -m` at run time (Rule 07: nothing hardcoded), and
# every one is overridable:
#
#   MemoryHigh   10 % of MemTotal   the hand is throttled before it is killed
#   MemoryMax    15 % of MemTotal   past this, the kernel kills this SCOPE, not the desk
#   MemorySwapMax 12.5 % of swap    a hand may not leak into the machine's swap
#
# A clean skip is a pass (RULES/25): on a host with no systemd user manager (macOS, a container
# without a session bus) the command runs unwrapped and the door SAYS SO — a silent downgrade would
# hide that the failsafe is absent on that machine.
#
# THE CEILING (plan 421): `--ceiling` adds the build ceiling of bin/agents/build-nice.sh (CPUWeight, a CPUQuota of
# half the cores, IOWeight, and `nice`) to the scope, so a worker and EVERYTHING it starts (browsers, test servers,
# gateways) stays under it. The scope is named in YMIR_CEILING_SCOPE for the processes inside, so build-nice.sh keeps
# their builds in this same scope, and the reaper finds them all in one cgroup: a cgroup is not escaped by setsid or
# by being reparented to systemd, as a process group is.
#
# THE RECORD: `--errand NAME` writes <records>/<unit> (errand, lead pid, pane, working directory, start) so seat-reap.sh can reap the scope
# when its worker ends or idles (bin/seat/errand-procs.py scopes). Records live per machine and user:
#   ${YMIR_AGENT_SCOPE_RECORDS:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir/agent-scopes}
#
# Usage:
#   agent-scope.sh [--max MB] [--high MB] [--swap MB] [--name NAME] [--ceiling] [--errand NAME] [--pane ID] [--cwd DIR] -- <command...>
#   agent-scope.sh adopt [--ceiling] [--errand NAME] [--pane ID] [--name NAME] PID  # a RUNNING agent and its children, scoped
#   agent-scope.sh limits                 # the numbers this machine gives
#   agent-scope.sh --check                 # can this host scope an agent? (0 yes, 0 clean skip says so)
#
# Env:
#   YMIR_AGENT_SCOPE=0        run unwrapped, deliberately (names itself in the output)
#   YMIR_AGENT_HIGH_MB / YMIR_AGENT_MAX_MB / YMIR_AGENT_SWAP_MB
#   YMIR_SCOPE_DRY=1          print the systemd-run line instead of running it (tests)
#
# Exit: the command's own exit status (0 from `limits`/`--check`).
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() { sed -n '2,45p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
say()  { printf '%s\n' "$*"; }

mem_total_mb() {
  free -m 2>/dev/null | awk '/^Mem:/{print $2}' | head -1
}
swap_total_mb() {
  free -m 2>/dev/null | awk '/^Swap:/{print $2}' | head -1
}
pct_of() {  # <value> <numerator> <denominator>
  case "${1:-}" in ''|*[!0-9]*) printf '0'; return 0 ;; esac
  printf '%s' "$(( $1 * $2 / $3 ))"
}

# THE ONE READING of the limits. `limits` prints it, the wrapper uses it — never two arithmetics.
read_limits() {
  local total swap
  total="$(mem_total_mb)"; swap="$(swap_total_mb)"
  HIGH_MB="${YMIR_AGENT_HIGH_MB:-$(pct_of "${total:-0}" 10 100)}"
  MAX_MB="${YMIR_AGENT_MAX_MB:-$(pct_of "${total:-0}" 15 100)}"
  SWAP_MB="${YMIR_AGENT_SWAP_MB:-$(pct_of "${swap:-0}" 125 1000)}"
  [ "${HIGH_MB:-0}" -gt 0 ] 2>/dev/null || HIGH_MB=512
  [ "${MAX_MB:-0}" -gt 0 ] 2>/dev/null || MAX_MB=1024
  case "${SWAP_MB:-0}" in ''|*[!0-9]*) SWAP_MB=256 ;; esac
}

# scoping_available — the user manager must answer, and `systemd-run --scope` must exist. A host with
# neither is not broken; it simply has no cgroup to put the hand in, and the caller is told.
scoping_available() {
  [ "${YMIR_AGENT_SCOPE:-1}" = "0" ] && return 1
  command -v systemd-run >/dev/null 2>&1 || return 1
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl --user is-system-running >/dev/null 2>&1 || systemctl --user status >/dev/null 2>&1 || return 1
  return 0
}

skip_reason() {
  [ "${YMIR_AGENT_SCOPE:-1}" = "0" ] && { printf 'YMIR_AGENT_SCOPE=0'; return; }
  command -v systemd-run >/dev/null 2>&1 || { printf 'no systemd-run on this host'; return; }
  command -v systemctl >/dev/null 2>&1 || { printf 'no systemctl on this host'; return; }
  printf 'no systemd user manager answered'
}

records_dir() { printf '%s' "${YMIR_AGENT_SCOPE_RECORDS:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir/agent-scopes}"; }

# write_record <unit> <errand> <lead-pid> [<cwd>] — one small file per scope: the reaper's only map from scope to errand
write_record() {
  local d; d="$(records_dir)"
  mkdir -p "$d" 2>/dev/null || return 0
  printf 'unit=%s\nerrand=%s\nlead=%s\npane=%s\ncwd=%s\nstarted=%s\nceiling=%s\n' "$1" "$2" "$3" "$PANE" "${4:-${CWD:-$PWD}}" "$(date +%s)" "$CEILING" \
    >"$d/$1" 2>/dev/null || true
}

# the build ceiling's properties come from its ONE arithmetic (build-nice.sh props), never a second copy here
ceiling_props() { "$SCRIPT_DIR/../agents/build-nice.sh" props 2>/dev/null; }

ACTION=""
NAME=""
CEILING=0
ERRAND=""
PANE=""
CWD=""
while [ $# -gt 0 ]; do
  case "$1" in
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    -h|--help) usage 0 ;;
    limits) ACTION=limits; shift ;;
    --check|check) ACTION=check; shift ;;
    --max) MAX_MB_OVERRIDE="${2:-}"; shift 2 ;;
    --high) HIGH_MB_OVERRIDE="${2:-}"; shift 2 ;;
    --swap) SWAP_MB_OVERRIDE="${2:-}"; shift 2 ;;
    --name) NAME="${2:-}"; shift 2 ;;
    --ceiling) CEILING=1; shift ;;
    --errand) ERRAND="${2:-}"; shift 2 ;;
    --pane) PANE="${2:-}"; shift 2 ;;
    --cwd) CWD="${2:-}"; shift 2 ;;
    adopt) ACTION=adopt; shift ;;
    --) shift; break ;;
    *) break ;;
  esac
done

# a unit name takes only [A-Za-z0-9:_.-]; an errand label may carry more
[ -n "$NAME" ] && NAME="$(printf '%s' "$NAME" | tr -c 'A-Za-z0-9:_.-' '-')"

read_limits
[ -n "${MAX_MB_OVERRIDE:-}" ] && MAX_MB="$MAX_MB_OVERRIDE"
[ -n "${HIGH_MB_OVERRIDE:-}" ] && HIGH_MB="$HIGH_MB_OVERRIDE"
[ -n "${SWAP_MB_OVERRIDE:-}" ] && SWAP_MB="$SWAP_MB_OVERRIDE"

print_limits() {
  printf 'agent-scope[1]{high_mb,max_mb,swap_max_mb,scope}:\n  "%s","%s","%s","%s"\n' \
    "$HIGH_MB" "$MAX_MB" "$SWAP_MB" "$(scoping_available && printf yes || printf "no — $(skip_reason)")"
}

case "$ACTION" in
  limits) print_limits; exit 0 ;;
  check)
    if scoping_available; then
      printf 'agent-scope-check[1]{verdict,note}:\n  "scoped","an agent runs in its own cgroup; MemoryMax=%sM so a kill stays local"\n' "$MAX_MB"
      exit 0
    fi
    printf 'agent-scope-check[1]{verdict,note}:\n  "clean skip","%s — the command runs unwrapped, and the failsafe is ABSENT on this host"\n' "$(skip_reason)"
    exit 0 ;;
esac

NICE="${YMIR_BUILD_NICE:-15}"
renice_tree() {  # <pid...> — nice is per THREAD on Linux, so every task of every pid is lowered
  local p
  for p in "$@"; do renice -n "$NICE" -p $(ls "/proc/$p/task" 2>/dev/null) >/dev/null 2>&1 || true; done
}

# ── adopt: a RUNNING agent (herdr's `agent start --kind` spawns it, so no wrapper can stand before it) ───────
# The agent and every descendant it has now go into one new scope through the user manager (the same
# StartTransientUnit call systemd-run makes for itself, given PIDs instead); what they start later inherits the
# cgroup. Exit 0 adopted, 1 refused (and says why), 2 usage.
if [ "$ACTION" = adopt ]; then
  lead="${1:-}"
  case "$lead" in ''|*[!0-9]*) printf 'error: adopt needs the agent pid\nhelp: agent-scope.sh adopt --ceiling --errand ID PID\n' >&2; exit 2 ;; esac
  [ -d "/proc/$lead" ] || { printf 'agent-scope: adopt refused — pid %s is not running\n' "$lead" >&2; exit 1; }
  mapfile -t pids < <(python3 "$SCRIPT_DIR/errand-procs.py" tree "$lead" 2>/dev/null)
  [ "${#pids[@]}" -gt 0 ] || pids=("$lead")
  if ! scoping_available || ! command -v busctl >/dev/null 2>&1; then
    printf 'agent-scope: clean skip — %s; pid %s stays unscoped\n' "$(command -v busctl >/dev/null 2>&1 && skip_reason || printf 'no busctl on this host')" "$lead" >&2
    [ "$CEILING" = 1 ] && renice_tree "${pids[@]}"
    exit 1
  fi
  [ -n "$NAME" ] || NAME="ymir-agent-$lead"
  args=(PIDs au "${#pids[@]}" "${pids[@]}"
        MemoryHigh t "$(( HIGH_MB * 1048576 ))" MemoryMax t "$(( MAX_MB * 1048576 ))"
        MemorySwapMax t "$(( SWAP_MB * 1048576 ))" CollectMode s inactive-or-failed)
  n=5
  if [ "$CEILING" = 1 ]; then
    while IFS= read -r kv; do
      case "$kv" in
        CPUWeight=*) args+=(CPUWeight t "${kv#*=}"); n=$((n + 1)) ;;
        IOWeight=*)  args+=(IOWeight t "${kv#*=}"); n=$((n + 1)) ;;
        CPUQuota=*)  q="${kv#*=}"; q="${q%\%}"; args+=(CPUQuotaPerSecUSec t "$(( q * 10000 ))"); n=$((n + 1)) ;;
      esac
    done < <(ceiling_props)
  fi
  if [ "${YMIR_SCOPE_DRY:-0}" = 1 ]; then printf 'adopt %s.scope %s %s\n' "$NAME" "$n" "${args[*]}"; exit 0; fi
  if ! busctl --user call org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager \
       StartTransientUnit 'ssa(sv)a(sa(sv))' "$NAME.scope" fail "$n" "${args[@]}" 0 >/dev/null 2>&1; then
    printf 'agent-scope: adopt refused — the user manager would not make %s.scope\n' "$NAME" >&2
    [ "$CEILING" = 1 ] && renice_tree "${pids[@]}"
    exit 1
  fi
  [ "$CEILING" = 1 ] && renice_tree "${pids[@]}"
  [ -n "$ERRAND" ] && write_record "$NAME.scope" "$ERRAND" "$lead" "${CWD:-$(readlink "/proc/$lead/cwd" 2>/dev/null)}"
  printf 'agent-scope[1]{adopted,scope,pids,ceiling}:\n  "%s","%s.scope","%s","%s"\n' "$lead" "$NAME" "${#pids[@]}" "$CEILING"
  exit 0
fi

[ $# -gt 0 ] || { printf 'error: nothing to run\nhelp: agent-scope.sh [--max MB] -- <command...>\n' >&2; exit 2; }

if ! scoping_available; then
  printf 'agent-scope: clean skip — %s; running the command unwrapped\n' "$(skip_reason)" >&2
  # the cgroup is absent, the priority is not: a ceiling still lowers the agent's nice
  [ "$CEILING" = 1 ] && exec nice -n "$NICE" "$@"
  exec "$@"
fi

[ -n "$NAME" ] || NAME="ymir-agent-$$-$(date +%s)"
extra=()
if [ "$CEILING" = 1 ]; then
  mapfile -t extra < <(ceiling_props)
  # THE DISK BUDGET (plan 436): the seat's environment carries the one shared build cache, so a
  # worker's cargo build never writes a private target under ~/.cache whatever door it came through.
  _benv=()
  _bc="$SCRIPT_DIR/../engine/build-cache.sh"
  if [ -x "$_bc" ]; then
    while IFS= read -r _kv; do
      case "$_kv" in *=*) _benv+=("$_kv") ;; esac
    done < <("$_bc" env-pairs 2>/dev/null || true)
  fi
  # inside the scope: the agent at low priority, and its scope named so its builds stay in it (build-nice.sh)
  set -- env "YMIR_CEILING_SCOPE=$NAME.scope" ${_benv[@]+"${_benv[@]}"} nice -n "$NICE" "$@"
fi
# --collect: a dead scope leaves no failed unit behind (a transient residue is not a record).
set -- systemd-run --user --scope --collect --quiet \
  --unit="$NAME" \
  -p "MemoryHigh=${HIGH_MB}M" \
  -p "MemoryMax=${MAX_MB}M" \
  -p "MemorySwapMax=${SWAP_MB}M" \
  ${extra[@]+"${extra[@]}"} \
  -- "$@"

if [ "${YMIR_SCOPE_DRY:-0}" = "1" ]; then
  printf '%s\n' "$*"
  exit 0
fi
# systemd-run --scope execs the command in THIS process, so this pid is the scope's lead
[ -n "$ERRAND" ] && write_record "$NAME.scope" "$ERRAND" "$$"
exec "$@"
