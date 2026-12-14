#!/usr/bin/env bash
# syn-watch-arm.sh — the ARM as a SERVICE, and this is its thin client.
#
# Sýn ("the one who sees") watches the runtime state and raises an actionable
# `signal:`/`stale:`/`check:`/`heartbeat:` line when the primary is needed. The
# Pi/OpenCode extensions (gna-pi-watch, syn-watch-arm.js) own the session side:
# they spawn this client, relay whatever it prints, deliver the wake, and spawn
# the next one.
#
# What changed, and why (plan 58, Phase 2 — 2026-09-27): the WATCH LOOP used to
# live in this file, so it lived and died with the session. When the session's
# lock owner went away the loop printed `watcher: retired - session lock is no
# longer held` and exited 0 in silence — a silent close the harness reads as
# "ended without an actionable reason", then retries and flaps. On 2026-09-27 it
# flapped all day and needed three hand re-arms.
#
# Now the loop is bin/pi/syn-watch.sh run — a standing service with its own lease
# that IDLES (never retires) when no session is seated and is restarted when it
# dies — and THIS file is the thin client:
#
#   · it enters a vacant helm (bin/vault/gleipnir-lock-lib.sh) exactly as before;
#   · it seats/attaches to the arm service for this home;
#   · it prints the same lines, in the same grammar, and exits when one is raised;
#   · the session's death no longer kills the watch.
#
# CLI (unchanged, so every harness adapter works as it stands):
#   syn-watch-arm.sh --restart
#   syn-watch-arm.sh --holder <role>     # declare whose helm (rodd, counsellor, or a harness name)
#   syn-watch-arm.sh --restart --attach-only   # attach to a helm THIS session holds; never acquire
#   syn-watch-arm.sh --handling-delivered <generation> --watcher-pid <pid>
#
# `BROKK_WATCH_INLINE=1` keeps the watch loop in this process — the pre-service
# shape, for a probe or a host with no way to seat a daemon.
case "${1-}" in
  -h|--help) sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# A SUCCESSOR that cannot take the helm is a FAILED successor, not an idle or a read-only one.
# The extension sets BROKK_WATCH_PREDECESSOR_ARM_PID when it spawns the next client; that client
# says why on one line and exits non-zero at once, so the extension's readiness wait and its
# retire budget both end inside a second. An ordinary arm (no predecessor) keeps exit 0.
successor_cannot_attach() {  # <reason>
  [ -n "${BROKK_WATCH_PREDECESSOR_ARM_PID:-}" ] || return 0
  printf 'watcher: FAILED - successor cannot attach: %s\n' "$1" >&2
  exit 3
}

# ── the helm runs the PIN (plan 257 H6) ─────────────────────────────────────
# The arm service runs the pinned runtime ($YMIR_RUNTIME_DIR); a client run from a
# working tree is the supervisor running whatever branch the last agent left checked
# out. So a client that is not the pin's hands over to the pin's client, and with no
# pin it says so and stands read-only (exit 0, the same shape as a session that does
# not own the helm). `YMIR_ARM_TREE=1` is the loud override for a probe or a test.
# shellcheck source=bin/pi/arm-pin-lib.sh
. "$SCRIPT_DIR/arm-pin-lib.sh"
arm_pin_admit; _pin_rc=$?
case "$_pin_rc" in
  0) [ -n "$ARM_PIN_REASON" ] && printf 'watcher: helm: %s\n' "$ARM_PIN_REASON" >&2 ;;
  3)
    if [ "${YMIR_ARM_PINNED:-0}" = 1 ]; then
      printf 'watcher: read-only - helm: refused — the pin handed over but its client still is not the pin (%s)\n' "$ARM_PIN_CLIENT" >&2
      successor_cannot_attach "the pin's client is not the pin"
      exit 0
    fi
    exec env -u BROKK_ROOT_OVERRIDE YMIR_ARM_PINNED=1 bash "$ARM_PIN_CLIENT" "$@" ;;
  *)
    printf 'watcher: read-only - helm: refused — %s\n' "$ARM_PIN_REASON" >&2
    successor_cannot_attach "helm refused: $ARM_PIN_REASON"
    exit 0 ;;
esac
unset _pin_rc

ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
BROKK_HOME="${BROKK_HOME:-$ROOT}"
# The wake queue is written by the Eindri handoff (bin/agents/eindri-acclaim.sh) into the
# OPERATOR'S HOME state — never the code tree. Both sides resolve it the same way,
# through bin/vault/hoard-lib.sh. The watcher must read the SAME queue: it once defaulted
# to the tree's state dir, so the handoff filled one queue and the watcher watched
# another, and no wake ever surfaced (2026-09-23). Same order of authority as the lib.
_STATE_GIVEN="${BROKK_STATE_OVERRIDE:-}"
if [ -z "${BROKK_STATE_OVERRIDE:-}" ]; then
  if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
    for _c in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../../vault/hoard-lib.sh"; do
      [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
    done
    unset _c
  fi
  hoard_state_dir _HS 2>/dev/null && BROKK_STATE_OVERRIDE="$_HS"
  unset _HS
fi
STATE="${BROKK_STATE_OVERRIDE:-$BROKK_HOME/state}"
# shellcheck source=bin/vault/gleipnir-lock-lib.sh
. "$SCRIPT_DIR/../vault/gleipnir-lock-lib.sh"

WATCH="$SCRIPT_DIR/syn-watch.sh"
POLL_SECONDS="${BROKK_WATCH_POLL_SECONDS:-5}"
DAEMON_GRACE_SECONDS="${BROKK_WATCH_DAEMON_GRACE_SECONDS:-15}"

EVENT="$STATE/.arm.event"
LEASE="$STATE/.arm.lease"

# The delivery confirmation the extension sends back once the wake it relayed has
# been handled and a successor is ready. It carries the generation this client
# printed, so the record names what was handled.
if [ "${1-}" = "--handling-delivered" ]; then
  generation=${2-}
  watcher_pid=${4-}
  mkdir -p "$STATE" 2>/dev/null || true
  [ -n "$generation" ] && printf '%s\n' "$generation" >"$STATE/.arm.handled" 2>/dev/null || true
  printf 'watcher: handling delivered generation=%s watcher-pid=%s\n' "$generation" "$watcher_pid"
  exit 0
fi

# ── the holder's role (plan 254) ────────────────────────────────────────────
# `--holder <role>` or `BROKK_ARM_ROLE` declares WHOSE helm this is; otherwise the
# session's own harness comm names it (pi → counsellor, the rest keep their name).
HOLDER_ROLE=""
# `--attach-only` (or BROKK_ARM_ATTACH_ONLY=1): the hook contract (2026-11-19). A Stop hook
# runs at every turn end, and the client below enters a VACANT helm by design — so a hook that
# ran `--restart` made any seat the primary whenever it found no owner (measured: the lock went
# 2243828 → 1557290 with 2243828 alive). Attach-only never acquires: it attaches when THIS
# session already holds the helm and exits 0 otherwise. Taking the helm is a deliberate
# `bin/voice/rodd-arm.sh hold`.
ATTACH_ONLY="${BROKK_ARM_ATTACH_ONLY:-0}"
while [ $# -gt 0 ]; do
  case "$1" in
    --holder) HOLDER_ROLE="${2-}"; shift 2 ;;
    --holder=*) HOLDER_ROLE="${1#--holder=}"; shift ;;
    --attach-only) ATTACH_ONLY=1; shift ;;
    *) shift ;;
  esac
done

# Attach-only is decided BEFORE any sweep: a session that does not hold the helm is
# read-only for drain and reap too, so it touches nothing and says so.
if [ "$ATTACH_ONLY" = 1 ]; then
  gleipnir_session_pid _ao_sess
  gleipnir_lock_owner _ao_owner 2>/dev/null || _ao_owner=""
  if [ -z "${_ao_owner:-}" ] || [ "$_ao_owner" != "${_ao_sess:-$$}" ]; then
    printf 'watcher: attach-only - this session does not hold the helm (owner=%s); nothing taken\n' "${_ao_owner:-none}" >&2
    successor_cannot_attach "this session does not hold the helm (owner=${_ao_owner:-none})"
    exit 0
  fi
  unset _ao_sess _ao_owner
fi

mkdir -p "$STATE"

# CATCH-UP ON RE-ARM (plan 58 Phase 3). The moment this arm recovers — the Pi
# extension's re-arm after a flap, a repair, or session start — reconcile what
# the dead window missed: sweep the handoff shelves into the durable wake queue
# BEFORE the lock and the poll loop, so recovery is never blind and an arm that
# is refused read-only has still reconciled. Idempotent via the shared ledger
# (bin/agents/eindri-wake-lib.sh); the cycle sweep below is the steady-state form.
# A SUCCESSOR owes the extension its ready line first. Both sweeps here took 9-26 s on a loaded box (measured
# 2026-12-14), past the extension's window, so a successor runs them beside itself (see successor_sweeps).
SUCCESSOR="${BROKK_WATCH_PREDECESSOR_ARM_PID:-}"
CATCH_UP=0
if [ -z "$SUCCESSOR" ] && [ -x "$SCRIPT_DIR/../agents/eindri-handoff.sh" ]; then
  _handoff_out="$(BROKK_STATE_OVERRIDE="$STATE" "$SCRIPT_DIR/../agents/eindri-handoff.sh" sweep 2>/dev/null)" || true
  CATCH_UP="$(printf '%s\n' "$_handoff_out" | sed -n 's/.*"sweep",\([0-9][0-9]*\),.*/\1/p' | head -n1)"
  [ -n "$CATCH_UP" ] || CATCH_UP=0
  printf 'watcher: catch-up sweep delivered=%s\n' "$CATCH_UP"
  unset _handoff_out
fi

[ -x "$WATCH" ] || { printf 'watcher: FAILED - the arm service door is missing: %s\n' "$WATCH" >&2; exit 1; }

# ── taking the arm closes the seats the hall has finished with ───────────────
# The sweep rides the ARM ROAD, not only the digest: a session that takes the helm
# is exactly the moment the house is observed, and a dead `eindri-*` workspace is
# something the next hand must not inherit. It is a statement, never a blocker:
# one TOON row, and a door that cannot answer costs nothing.
if [ -z "$SUCCESSOR" ] && [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ]; then
  _sweep="$(BROKK_HOME="$BROKK_HOME" BROKK_STATE_OVERRIDE="$STATE" \
    bash "$SCRIPT_DIR/../seat/seat-reap.sh" --sweep 2>/dev/null | sed -n '1,3p' || true)"
  [ -n "$_sweep" ] && printf 'sweep: %s\n' "$(printf '%s' "$_sweep" | tr '\n' ' ')"
fi

# The successor's sweeps: off this client's pipes (a child holding them keeps the extension from seeing the
# client close), one at a time, under their own name (a subshell would read as a second arm in `ps`), and
# their words kept in $STATE/.arm.sweep.
successor_sweeps() {
  local holder=""
  holder="$(cat "$STATE/.arm.sweep.pid" 2>/dev/null || true)"
  case "$holder" in ''|*[!0-9]*) : ;; *) gleipnir_pid_alive "$holder" && return 0 ;; esac
  # shellcheck disable=SC2016 # expanded by the child from its own arguments
  bash -c '
    [ -x "$2/../agents/eindri-handoff.sh" ] && BROKK_STATE_OVERRIDE="$1" "$2/../agents/eindri-handoff.sh" sweep
    [ -x "$2/../seat/seat-reap.sh" ] && BROKK_HOME="$3" BROKK_STATE_OVERRIDE="$1" bash "$2/../seat/seat-reap.sh" --sweep
  ' arm-sweeps "$STATE" "$SCRIPT_DIR" "$BROKK_HOME" </dev/null >"$STATE/.arm.sweep" 2>&1 &
  printf '%s\n' "$!" >"$STATE/.arm.sweep.pid"
}
[ -n "$SUCCESSOR" ] && successor_sweeps

# ── the helm ────────────────────────────────────────────────────────────────
# A live-session contract: enter a VACANT helm (no owner, or an owner verifiably
# gone) through the lib's acquire; only a genuinely live other session is refused.

lock_owner=$(gleipnir_lock_owner _lo 2>/dev/null; printf '%s' "${_lo:-}")
if [ "$ATTACH_ONLY" != 1 ] && { [ -z "$lock_owner" ] || ! gleipnir_pid_alive "$lock_owner"; }; then
  if ! gleipnir_lock_acquire; then
    printf 'watcher: read-only - the session helm is held by another live session\n' >&2
    successor_cannot_attach "the session helm is held by another live session"
    exit 0
  fi
fi

# A client attaches ONLY when this shell's session holds the helm (2026-11-10). The
# acquire block above SKIPS a live owner, and the client used to attach anyway — so a
# second session that never held the helm still received wakes. Only the failed-acquire
# branch exited read-only; a live stranger session did not. The gate is the whole rule:
# a session that does not own the helm is read-only, whatever else happened above.
# The test is EXACTLY the acquire contract — the recorded owner is this session's pid —
# because `gleipnir_lock_owned` walks the ancestry instead and misreads an explicit
# BROKK_SESSION_PID (acquire uses session pid; owned does not). One definition, here.
gleipnir_session_pid _sess
sess="${_sess:-$$}"
gleipnir_lock_owner _helm
if [ -z "$_helm" ] || [ "$_helm" != "$sess" ]; then
  printf 'watcher: read-only - this session does not hold the helm (another live session does)\n' >&2
  successor_cannot_attach "this session does not hold the helm"
  exit 0
fi

# ── the helm's role (plan 254) ──────────────────────────────────────────────
# Clause 2: the claimant must be a live harness in HARNESS_COMMS. Clause 3: the
# role must be one it can work — rodd, counsellor, or a harness name. Anything
# else is refused LOUDLY with the failing clause named, never silently inherited.
# The process name of a pid: /proc where it exists (Linux), ps where it does not (macOS).
proc_comm() {
  local c=""
  c="$(cat "/proc/$1/comm" 2>/dev/null || true)"
  [ -n "$c" ] || c="$(ps -o comm= -p "$1" 2>/dev/null | sed 's#.*/##' | tr -d '[:space:]' || true)"
  printf '%s' "$c"
}
role_from_comm() {
  local comm=""
  comm="$(proc_comm "$1")"
  case "$comm" in
    pi) printf 'counsellor' ;;
    opencode|claude|cursor|codex|grok|kimi|muse|hermes) printf '%s' "$comm" ;;
    *) printf 'unknown' ;;
  esac
}
role_is_known() {
  case "$1" in
    rodd|counsellor|pi|opencode|claude|cursor|codex|grok|kimi|muse|hermes) return 0 ;;
    *) return 1 ;;
  esac
}
comm="$(proc_comm "$sess")"
case "$comm" in
  pi|opencode|claude|cursor|codex|grok|kimi|muse|hermes) : ;;
  *) printf 'watcher: refused — clause 2: the claimant (pid %s, comm %s) is not a live harness in HARNESS_COMMS\n' "$sess" "${comm:-unknown}" >&2; exit 1 ;;
esac
ROLE="${HOLDER_ROLE:-${BROKK_ARM_ROLE:-}}"
[ -n "$ROLE" ] || ROLE="$(role_from_comm "$sess")"
if ! role_is_known "$ROLE"; then
  printf 'watcher: refused — clause 3: role %s is not one this seat can work (rodd, counsellor, or a harness name); declare BROKK_ARM_ROLE or --holder\n' "$ROLE" >&2
  exit 1
fi
# Clause 4 (plans 254 B1c · 257 H7): a holder that cannot resolve its own HOST or its
# FLEET ROLE does not take the helm — it stands read-only and names the missing field. A
# supervisor that does not know which machine it stands on cannot tell its own wakes from
# a peer's. The engine is the one resolver (bin/seat/helm-identity.sh --check asks it).
if [ -x "$SCRIPT_DIR/../seat/helm-identity.sh" ]; then
  if ! _ident="$(bash "$SCRIPT_DIR/../seat/helm-identity.sh" --check 2>&1)"; then
    printf 'watcher: read-only — clause 4: %s\n' "$(printf '%s' "$_ident" | grep -m1 -E 'refused|cannot' || printf '%s' "$_ident" | head -1)" >&2
    exit 1
  fi
fi
printf 'role=%s session=%s\n' "$ROLE" "$sess" > "$STATE/.arm.role" 2>/dev/null || true
printf 'watcher: helm role=%s session=%s\n' "$ROLE" "$sess"

# ONE client per session (2026-11-10). Every Stop spawns a new client, and the earlier
# clients of the SAME session used to wait beside it, so one signal rewoke the session
# five times (measured: one Claude pid had five clients waiting). A new client retires
# its own session's older clients. Another session's clients are never touched — the
# helm gate above already refused a session that does not hold it.
clients="$STATE/.arm.clients"
mkdir -p "$clients" 2>/dev/null || true
client_file="$clients/$sess.pids"
_is_arm_client() {  # /proc on Linux; ps where there is no /proc (macOS)
  if [ -r "/proc/$1/cmdline" ]; then grep -qa 'syn-watch-arm' "/proc/$1/cmdline" 2>/dev/null
  else ps -o command= -p "$1" 2>/dev/null | grep -q 'syn-watch-arm'; fi
}
if [ -r "$client_file" ]; then
  while IFS= read -r _p; do
    case "$_p" in ''|*[!0-9]*) continue ;; esac
    [ "$_p" = "$$" ] && continue
    if gleipnir_pid_alive "$_p" && _is_arm_client "$_p"; then
      kill "$_p" 2>/dev/null || true
      printf 'watcher: retired an older client %s of this session\n' "$_p" >&2
    fi
  done < "$client_file"
fi
printf '%s\n' "$$" > "$client_file"
cleanup_client() {
  [ -r "$client_file" ] || return 0
  grep -vx "$$" "$client_file" > "$client_file.tmp.$$" 2>/dev/null \
    && mv "$client_file.tmp.$$" "$client_file" 2>/dev/null \
    || rm -f "$client_file.tmp.$$"
}
trap cleanup_client EXIT

lease_alive() {
  local pid st state
  [ -r "$LEASE" ] || return 1
  pid=$(sed -n 's/^pid=\([^ ]*\).*/\1/p' "$LEASE" | head -1)
  st=$(sed -n 's/.*starttime=\([^ ]*\).*/\1/p' "$LEASE" | head -1)
  state=$(awk '{ for (i = 1; i <= NF; i++) if (index($i, "state=") == 1) { print substr($i, 7); exit } }' "$LEASE" 2>/dev/null)
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  [ "$state" = "$STATE" ] || return 1
  gleipnir_pid_alive "$pid" "$st"
}

lease_part() {  # <key> — one field of the live lease
  [ -r "$LEASE" ] || return 0
  awk -v k="$1=" '{ for (i = 1; i <= NF; i++) if (index($i, k) == 1) { print substr($i, length(k) + 1); exit } }' "$LEASE" 2>/dev/null || true
}

# ── the inline shape (pre-service; opt-in only) ─────────────────────────────
if [ "${BROKK_WATCH_INLINE:-0}" = 1 ]; then
  printf 'watcher: started pid=%s recovery-generation=inline-%s\n' "$$" "$$"
  printf 'watcher: attached - inline watch loop (BROKK_WATCH_INLINE=1) state=%s\n' "$STATE"
  exec "$WATCH" run --emit
fi

# ── the service ─────────────────────────────────────────────────────────────
next_gen="$(cat "$STATE/.arm.gen" 2>/dev/null || true)"
case "$next_gen" in ''|*[!0-9]*) next_gen=0 ;; esac
# Readiness is declared BEFORE the seat is proven, so a seat that cannot rise is
# relayed as an actionable line rather than a silent close the harness retries.
printf 'watcher: started pid=%s recovery-generation=svc.0.%s\n' "$$" "$((next_gen + 1))"

lease_alive || "$WATCH" start >/dev/null 2>&1 || true
if ! lease_alive; then
  printf 'stale: arm service is down - no live lease for %s (remedy: bin/pi/syn-watch.sh start)\n' "$STATE"
  exit 0
fi
svc_pid="$(lease_part pid)"
svc_gen="$(lease_part gen)"
svc_mode="$(lease_part mode)"
printf 'watcher: attached - arm service up pid=%s mode=%s gen=%s recovery-generation=svc.%s.%s state=%s\n' \
  "${svc_pid:-none}" "${svc_mode:-unknown}" "${svc_gen:-0}" "${svc_pid:-0}" "${svc_gen:-0}" "$STATE"

# ── relay ───────────────────────────────────────────────────────────────────
# The service raises ONE line into .arm.event; this client carries it out and
# exits, exactly as the old loop did when it ended on an actionable line.
deliver_pending() {
  local line
  [ -s "$EVENT" ] || return 1
  line="$(head -n1 "$EVENT" 2>/dev/null || true)"
  [ -n "$line" ] || return 1
  # A line raised between the read and the removal must not be swallowed.
  [ "$(head -n1 "$EVENT" 2>/dev/null || true)" = "$line" ] || return 1
  rm -f "$EVENT" 2>/dev/null || true
  printf '%s\n' "$line"
}

if deliver_pending; then exit 0; fi

down_since=0
while :; do
  sleep "$POLL_SECONDS"
  if deliver_pending; then exit 0; fi
  if ! lease_alive; then
    # A systemd restart is invisible here: it is back inside the grace window.
    # Past the grace the client re-seats the service itself — a dead arm that can
    # be raised again is not news the model needs; one that cannot is.
    [ "$down_since" = 0 ] && down_since="$(date -u +%s)"
    if [ "$(( $(date -u +%s) - down_since ))" -ge "$DAEMON_GRACE_SECONDS" ]; then
      "$WATCH" start >/dev/null 2>&1 || true
      if lease_alive; then
        printf 'watcher: re-seated the arm service pid=%s state=%s\n' "$(lease_part pid)" "$STATE" >&2
        down_since=0
      else
        printf 'stale: arm service is down - the watch could not be re-seated (remedy: bin/pi/syn-watch.sh status)\n'
        exit 0
      fi
    fi
  else
    down_since=0
  fi
done
