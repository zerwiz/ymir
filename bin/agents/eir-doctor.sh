#!/usr/bin/env bash
# eir-doctor.sh — Eir, the healer: diagnose the running system, then mend it.
#
# Eir composes the surfaces that already own their health — she does not
# re-implement them. `check` (default) reports each surface; `fix` runs the
# matching repair path for the broken ones. She never arms supervision (the
# harness extension owns that) and never touches a tracked tree.
#
# Usage:
#   eir-doctor.sh [check]                  # diagnose every surface, aggregate TOON
#   eir-doctor.sh check --contract         # also fail an owed surface with no mend, decision or declared_off
#   eir-doctor.sh fix [surface…]           # mend the broken (or only the named), then re-check
#   eir-doctor.sh fix --safe [surface…]    # mend only what config/surfaces.yaml calls `safe`; list the
#                                          # rest as OWED with the exact command (Gróa runs this one)
#   eir-doctor.sh --version
#
# The surfaces, their order, their roles and their risk class come from config/surfaces.yaml (plan 278),
# read by bin/agents/surfaces.py — the same rows Gróa reads. Without the register Eir falls back to its own
# list and treats every mend as `ask`.

# card:
#   id: doctor
#   name: Eir
#   does: check every surface of the install and mend what is broken
#   when: repair the install; diagnose the system; health check
#   run: bin/agents/eir-doctor.sh check
#   effect: read, write
#   test: bin/agents/tests/test_eir_register.sh
#   mcp: ymir_heal
# end card
set -u
# the bash floor (RULES/05): macOS ships bash 3.2 — re-run under bash >= 4, or say how to get one
[ "${BASH_VERSINFO[0]:-0}" -ge 4 ] || { . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../fleet/ymir-platform.sh" && ymir_bash_floor "$@"; }
# The ONE resolver (Rule 07): env -> the recorded choice -> the one default.
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _yc in "${ROOT:-}/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/hoard-lib.sh"; do
    [ -n "$_yc" ] && [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yc
fi
if [ -z "${YMIR_HOME:-}" ] && command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
STATE="${BROKK_STATE_OVERRIDE:-$YMIR_HOME/state}"
# The decisions ledger and the owed-age markers live in the shared home state (never a seat's private
# scratch state), so a debt's age survives a new session and the operator sees one ledger (plan 444).
if [ -n "${YMIR_STATE_DIR:-}" ]; then LEDGER_STATE="$YMIR_STATE_DIR"
elif [ -n "${YMIR_HOME:-}" ]; then LEDGER_STATE="$YMIR_HOME/state"
else LEDGER_STATE="$STATE"; fi

# The cloth: colour and marks for the human reading this report; the TOON rows on
# stdout stay the data (bin/desktop/ymir-style.sh).
if [ -z "${YMIR_STYLE_LOADED:-}" ]; then . "$SCRIPT_DIR/../desktop/ymir-style.sh"; YMIR_STYLE_LOADED=1; fi
style_init
# Where an app lives: apps/<surface> in a clone, node_modules/@zerwiz/<pkg> in an
# npm install — both shapes, one resolver (bin/desktop/app-lib.sh).
if [ -z "${YMIR_APP_LIB_LOADED:-}" ]; then
  _ya="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _yac in "$_ya/app-lib.sh" "$(CDPATH='' cd "$_ya" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)/bin/desktop/app-lib.sh"; do
    [ -r "$_yac" ] && { . "$_yac"; YMIR_APP_LIB_LOADED=1; break; }
  done
  unset _ya _yac
fi
app_dir sessrumnir APP_SESSRUMNIR || APP_SESSRUMNIR=""


case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;; -h|--help|"") sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
ACTION="${1:-check}"; shift || true
# `fix` takes --safe and surface names (plan 278); `check` takes --contract (plan 444).
FIX_SAFE=0; FIX_ONLY=""; CONTRACT=0
if [ "$ACTION" = fix ]; then
  while [ $# -gt 0 ]; do
    case "$1" in
      --safe) FIX_SAFE=1 ;;
      -*)     printf 'error: unknown flag %s\nhelp: bin/agents/eir-doctor.sh fix [--safe] [surface…]\n' "$1" >&2; exit 2 ;;
      *)      FIX_ONLY="$FIX_ONLY $1" ;;
    esac
    shift
  done
else
  while [ $# -gt 0 ]; do
    case "$1" in
      --contract) CONTRACT=1 ;;
      -*)         printf 'error: unknown flag %s\nhelp: bin/agents/eir-doctor.sh check [--contract]\n' "$1" >&2; exit 2 ;;
    esac
    shift
  done
fi

have() { command -v "$1" >/dev/null 2>&1; }
# A bounded call: exit 124 when the bound is hit. A layer with no `timeout` runs the call unbounded (RULES/05).
bounded() { local s=$1; shift; if have timeout; then timeout "$s" "$@"; else "$@"; fi; }
say_ok() { return 0; }

# ── the platform and the role: a `hand` on Android is a lawful substrate with
# lawful absences. Before 2026-10-21 Eir asked every surface the same question
# everywhere, so the phone reported ten red rows — vault (cryptsetup cannot exist
# under Android), desktop shells (Electron is not built for bionic), autoboot (no
# systemd) — and the two REAL breaks hid among eight false ones. Rule 25: probe,
# never assume; and a clean skip is a pass.
PLATFORM="linux"
if [ -n "${PREFIX:-}" ] && [ -d "${PREFIX:-}/etc" ]; then PLATFORM="termux"; fi
ROLE=""
for _seat in "${HOME}/.pi/agent/extensions/.ymir-seat" "${YMIR_HOME:-/nonexistent}/state/.ymir-seat"; do
  [ -r "$_seat" ] || continue
  ROLE="$(sed -n 's/^role=//p' "$_seat" 2>/dev/null | head -1)"
  [ -n "$ROLE" ] && break
done
unset _seat
FLEET_ROLES="${YMIR_EIR_ROLES-}"
if [ -z "${YMIR_EIR_ROLES+set}" ] && [ -x "$SCRIPT_DIR/../fleet/role.sh" ]; then
  FLEET_ROLES="$(timeout 10 "$SCRIPT_DIR/../fleet/role.sh" resolve 2>/dev/null | tr ',\n' '  ' | sed 's/  */ /g; s/^ //; s/ $//')"
fi

# surface_skip <surface> — 0 when this substrate/role cannot owe the surface.
surface_skip() {
  # The register's roles (plan 278): a surface declared for other roles is not this seat's to owe.
  # The FLEET role is read once from the fleet registry (bin/fleet/role.sh), never the seat's own word
  # (`.ymir-seat` role= names the agent's office, e.g. counsellor). Unresolved: the seat owes everything.
  local _ro="${SURF_ROLES[$1]:-all}" _fr
  if [ "$_ro" != all ] && [ -n "$FLEET_ROLES" ]; then
    for _fr in $FLEET_ROLES; do case ",$_ro," in *",$_fr,"*) _ro=all; break ;; esac; done
    [ "$_ro" = all ] || return 0
  fi
  # A unit check needs systemd (RULES/05: a clean, named skip on another platform layer).
  if [ "$1" = unitdrift ] && ! command -v systemctl >/dev/null 2>&1; then return 0; fi
  # The mail desk is a systemd user unit; a substrate without systemd cannot owe it
  # (a hand). A clean skip with its reason is a pass (RULES/25).
  if [ "$1" = mail ] && [ "$PLATFORM" = termux ]; then return 0; fi
  # No systemd, no unit to keep on the pin (RULES/05: a clean, named skip on another platform layer).
  if [ "$1" = runtimepin ] && ! command -v systemctl >/dev/null 2>&1; then return 0; fi
  [ "$ROLE" = "hand" ] || return 1
  case "$1" in
    # Hnitbjörg needs cryptsetup + loop devices; a hand has neither, and by law the
    # vault is a server-side property (Rule 15/16), never the roaming seat's.
    vault)      return 0 ;;
    # The Electron shells are not built for Android; the seat is the harness.
    shells|sessrumnir|bilskirnir) return 0 ;;
    # No systemd on Android: there is no boot unit to enable. The Pi watcher owns
    # supervision here, and `ymir-autoboot.sh verify` already names the gap.
    autoboot)   return 0 ;;
    # A hand runs no pinned runtime and supervises nothing: the arm and Rödd live on a seat.
    armpin)     return 0 ;;
    # The desk is a systemd user unit: a substrate without systemd (a hand) cannot
    # owe it — and the arm's own door already names that gap.
    mail)       return 0 ;;
    # a hand runs no arm service and no Rödd window: there is no pin for it to owe
    armpin)     return 0 ;;
    runtimepin) return 0 ;;
  esac
  return 1
}

# surface_ok <surface> — 0 when the surface is satisfied by another door.
surface_ok() {
  case "$1" in
    # herdr is one pane backend; tmux is the other, and it is the one this platform has.
    herdr) have tmux ;;
    *) return 1 ;;
  esac
}

surface_detail_skip() {
  case "$1" in
    vault)      printf '%s\n' 'not this seat (no cryptsetup/loop devices on Android)' ;;
    shells|sessrumnir|bilskirnir) printf '%s\n' 'not this seat (desktop shells are not built for bionic)' ;;
    autoboot)   printf '%s\n' 'not this seat (no systemd; the Pi watcher owns supervision)' ;;
    armpin)     printf '%s\n' 'not this seat (a hand runs no pinned runtime)' ;;
    runtimepin) printf '%s\n' 'not this seat (no systemd: no unit to keep on the pin)' ;;
    mail)       printf '%s\n' 'not this seat (no systemd: the desk is a user unit)' ;;
    unitdrift)  printf '%s\n' 'not this seat (no systemd: no unit to compare with its source)' ;;
    *)          if [ "${SURF_ROLES[$1]:-all}" != all ]; then printf 'not this seat (the register owes it to: %s)\n' "${SURF_ROLES[$1]}"
                else printf '%s\n' 'skip'; fi ;;
  esac
}

# Each surface: `s_<name>` = healthy? (exit 0), `f_<name>` = the repair.
SURFACES=(floors seatpaths hooks renewal housewatch packaging herdr a2abridge agentroad hermes snotra voice council sessrumnir bilskirnir apps hnoss shells graphics well memory mail unitdrift powercap mcp browser huginn harness pidoor pirun claudehooks opencode arm armpin runtimepin roddhelm lock gates gatepack migrations hoard autoboot vault vaultkeys secrets-perms ward seats seatreap models nornir headset containers projects tea)

# ── the register (plan 278): config/surfaces.yaml names the surfaces, their roles and their risk class ──
# The array above is the FALLBACK, kept until every seat carries the register. Without the register every
# mend is `ask`, so an update can never mend more than it should because a file was missing.
declare -A SURF_RISK=() SURF_ROLES=() SURF_WHY=() SURF_NEEDS=()
SURF_REGISTER="${YMIR_EIR_REGISTER:-$ROOT/config/surfaces.yaml}"
SURF_SOURCE="fallback"
if _rows="$(python3 -I "$SCRIPT_DIR/surfaces.py" "$SURF_REGISTER" 2>/dev/null)" && [ -n "$_rows" ]; then
  _list=()
  while IFS=$'\t' read -r _n _r _ro _w _need; do
    [ -n "$_n" ] || continue
    _list+=("$_n"); SURF_RISK[$_n]="$_r"; SURF_ROLES[$_n]="$_ro"; SURF_WHY[$_n]="$_w"; SURF_NEEDS[$_n]="${_need:-}"
  done <<<"$_rows"
  SURFACES=("${_list[@]}"); SURF_SOURCE="register"
  unset _list _n _r _ro _w _need
fi
unset _rows
surface_risk() { printf '%s' "${SURF_RISK[$1]:-ask}"; }
surface_needs() { printf '%s' "${SURF_NEEDS[$1]:-}"; }
# needs_missing <surface> — 0 when a declared package need is not on this seat (plan 444).
needs_missing() {
  local n pkg; n="$(surface_needs "$1")"
  [ -n "$n" ] || return 1
  case "$n" in
    npm:*)
      pkg="${n#npm:}"
      command -v "$pkg" >/dev/null 2>&1 && return 1
      command -v npm >/dev/null 2>&1 && [ -x "$(npm prefix -g 2>/dev/null)/bin/${pkg##*/}" ] && return 1
      return 0 ;;
    *) return 1 ;;
  esac
}
# needs_installer <surface> — the installer door a human (or a named mend) runs for a package need.
needs_installer() {
  local n pkg; n="$(surface_needs "$1")"
  case "$n" in
    npm:open-design-mcp) printf '%s' "$SCRIPT_DIR/../pi/hnoss-ensure.sh ensure --install" ;;
    npm:*) pkg="${n#npm:}"; printf 'npm i -g %s' "$pkg" ;;
    *) printf 'bin/agents/eir-doctor.sh fix %s' "$1" ;;
  esac
}
# A surface the register calls safe can still be blocked by something no unattended
# mend may touch (runtimepin: an UNREGISTERED unit or a pin commit not on origin).
# That is report-only, never a failed safe mend.
surface_unmendable() {
  case "$1" in
    runtimepin) runtimepin_unmendable ;;
    *) return 1 ;;
  esac
}
# Test seam: extra surfaces defined by a test, honoured only under YMIR_EIR_TEST=1 (never in a real run).
if [ "${YMIR_EIR_TEST:-}" = 1 ] && [ -n "${YMIR_EIR_TEST_SURFACES:-}" ] && [ -r "$YMIR_EIR_TEST_SURFACES" ]; then
  # shellcheck source=/dev/null
  . "$YMIR_EIR_TEST_SURFACES"
fi

# ── the three surfaces the 2026-11-03 Windows audit found, and the rule they read ──────────
# A SEAT IS NOT UPDATED BY A PULL. The checkout moves; the installed hooks, the PATH a later
# shell sees, and the packaging that builds the door do not. These three ask the doors that own
# those answers, so `eir-doctor check` names the same faults the installer and Gróa heal.
seat_profile() {  # the profile this operator's shell actually reads (probed, never assumed)
  case "${SHELL##*/}" in zsh) printf '%s' "$HOME/.zprofile" ;; *) printf '%s' "$HOME/.profile" ;; esac
}
s_seatpaths() {
  local d f; f="$(seat_profile)"
  for d in "$HOME/.bun/bin" "$HOME/.local/bin"; do
    [ -d "$d" ] || continue
    grep -qF "$d" "$f" 2>/dev/null || return 1     # provisioned, but no login shell would find it
  done
  return 0
}
f_seatpaths() { "$SCRIPT_DIR/../engine/prereq-ensure.sh" --persist-path >/dev/null 2>&1; }

# ── seats: the two faults of 2026-11-10, plus the sweep that closes finished seats ──
# (a) `~/.pi/agent/extensions/.ymir-root` must never name a LINKED WORKTREE — a root is a
#     home, a worktree is an errand, and the errand dies. (b) no Eindri worktree may carry
#     the broken `rm -rf .pi/extensions` + assume-unchanged state that made git report all
#     45 extension files as deleted. (c) the sweep that closes finished seats must be
#     seated on every harness this host actually runs.
# One test for a linked worktree: --git-common-dir and --git-dir resolve to different
# paths (the same expression lives in bin/seat/valknut-load.sh and migration 0019).
_is_linked_worktree() {  # <path>
  local p=${1:-.} common own
  common="$(git -C "$p" rev-parse --git-common-dir 2>/dev/null)" || return 1
  own="$(git -C "$p" rev-parse --git-dir 2>/dev/null)" || return 1
  [ -n "$common" ] && [ -n "$own" ] || return 1
  [ "$(CDPATH='' cd "$p" && CDPATH='' cd "$common" 2>/dev/null && pwd -P)" \
    = "$(CDPATH='' cd "$p" && CDPATH='' cd "$own" 2>/dev/null && pwd -P)" ] && return 1
  return 0
}
s_seats() {
  local pointer="${PI_EXT_HOME:-$HOME/.pi/agent/extensions}/.ymir-root" line
  if [ -r "$pointer" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      case "$line" in */.yggdrasil/*|*/.yggdrasil) return 1 ;; esac
      [ -d "$line" ] && _is_linked_worktree "$line" && return 1
    done <"$pointer"
  fi
  local wt dirty
  while IFS= read -r wt; do
    [ -n "$wt" ] || continue
    case "$wt" in */.yggdrasil/*) ;; *) continue ;; esac
    [ -d "$wt" ] || continue
    dirty="$(git -C "$wt" status --porcelain 2>/dev/null | grep -c '^\( \{0,1\}\)D  *\.pi/extensions/')"
    [ "${dirty:-0}" = 0 ] || return 1
  done < <(git -C "$ROOT" worktree list --porcelain 2>/dev/null | awk '/^worktree /{print substr($0,10)}')
  [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ] || return 1
  "$SCRIPT_DIR/../seat/seat-reap.sh" --check >/dev/null 2>&1
}
f_seats() {
  # The two structural faults are the migration's to mend (one door, called by install,
  # by Gróa and by Eir alike); the harness hooks are the sweep door's own.
  [ -x "$SCRIPT_DIR/../engine/ymir-migrate.sh" ] && "$SCRIPT_DIR/../engine/ymir-migrate.sh" apply >/dev/null 2>&1
  [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ] && "$SCRIPT_DIR/../seat/seat-reap.sh" --install >/dev/null 2>&1
  s_seats
}
# The row's detail is ONE clean line: what the sweep's own --check says is not seated, or the harnesses
# it is seated on. (It once printed `the seat wire` with no newline and then the first line of
# `--list`, a TOON header, so the row read as malformed.)
seats_detail() {
  local door="$SCRIPT_DIR/../seat/seat-reap.sh" out bad seated
  [ -x "$door" ] || { printf 'the sweep door is missing (bin/seat/seat-reap.sh)'; return 0; }
  out="$("$door" --check 2>/dev/null)"
  bad="$(printf '%s\n' "$out" | awk -F'","' '/NOT SEATED/{gsub(/^ *"/,"",$1); printf "%s%s", (n++?", ":""), $1}')"
  if [ -n "$bad" ]; then
    printf 'the seat wire is not seated on: %s — bin/seat/seat-reap.sh --install' "$bad"
  else
    seated="$(printf '%s\n' "$out" | awk -F'","' '/","seated","/{gsub(/^ *"/,"",$1); printf "%s%s", (n++?" · ":""), $1}')"
    printf 'the seat wire is seated%s' "${seated:+ on $seated}"
  fi
}
# ── seatreap (plan 255): a seat kept as finished-idle past a day is the fault the
# sweep exists to clear. Where herdr is absent there is no seat to judge — a clean
# skip with its reason, never a guess (RULES/25).
s_seatreap() {
  have herdr || return 0
  local door="$SCRIPT_DIR/../seat/seat-reap.sh" now d f base id age
  [ -x "$door" ] || return 1
  now="$(date +%s)"
  for d in "$STATE" "$ROOT/state"; do
    [ -d "$d" ] || continue
    for f in "$d"/.*.idle-since; do
      [ -f "$f" ] || continue
      base="${f##*/}"; base="${base#.}"; id="${base%.idle-since}"
      # a closed errand's lifecycle record retires its idle stamp, even if one survived an older close (plan 438)
      if [ -r "$d/errands/$id.life" ] && awk -F'\t' '$2=="closed"||$2=="closed-by-hand"||$2=="vanished-by-hand"{ok=1} END{exit ok?0:1}' "$d/errands/$id.life" 2>/dev/null; then
        continue
      fi
      age=$(( now - $(head -n1 "$f" 2>/dev/null | tr -dc '0-9') ))
      [ "${age:-0}" -gt 86400 ] && return 1
    done
  done
  return 0
}
f_seatreap() {
  [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ] && "$SCRIPT_DIR/../seat/seat-reap.sh" --sweep >/dev/null 2>&1
  s_seatreap
}
s_hooks() {
  local hooks; hooks="$(cd "$ROOT" && git rev-parse --git-path hooks 2>/dev/null || printf '.git/hooks')"
  case "$hooks" in /*) ;; *) hooks="$ROOT/$hooks" ;; esac
  [ -x "$hooks/pre-commit" ] && [ -x "$hooks/pre-push" ] || return 1
  # A hook that BAKES a home path dies when that tree is reclaimed, and takes every ward with it
  # (the pre-push hook was taught this on 2026-10-20; the pre-commit one still baked a path).
  ! grep -q "^\"/home/\|^\"/Users/" "$hooks/pre-commit" 2>/dev/null
}
f_hooks() {
  [ -x "$SCRIPT_DIR/../gates/guards/secret-guard.sh" ] && "$SCRIPT_DIR/../gates/guards/secret-guard.sh" --install >/dev/null 2>&1
  [ -x "$SCRIPT_DIR/../gates/guards/fixes-guard.sh" ] && "$SCRIPT_DIR/../gates/guards/fixes-guard.sh" --install >/dev/null 2>&1
}
# The packaged door: every path a shipped installer names must exist, and the host must be able
# to say what it can build. A broken directive is named by the ward; there is no mending here —
# it is a code change, so the fix row points at the ward.
s_packaging() { [ -x "$SCRIPT_DIR/../gates/guards/packaging-guard.sh" ] && "$SCRIPT_DIR/../gates/guards/packaging-guard.sh" --repo "$ROOT" check >/dev/null 2>&1; }

s_floors()    { [ -x "$SCRIPT_DIR/../engine/prereq-ensure.sh" ] && "$SCRIPT_DIR/../engine/prereq-ensure.sh" status >/dev/null 2>&1; }
f_floors()    { "$SCRIPT_DIR/../engine/prereq-ensure.sh" ensure --install >/dev/null 2>&1; }
s_tea()       { python3 -I "$SCRIPT_DIR/../engine/tea_ensure.py" status >/dev/null 2>&1; }
f_tea()       { python3 -I "$SCRIPT_DIR/../engine/tea_ensure.py" ensure >/dev/null 2>&1; }
s_herdr()     { [ -x "$SCRIPT_DIR/../seat/herdr-ensure.sh" ] && "$SCRIPT_DIR/../seat/herdr-ensure.sh" status >/dev/null 2>&1; }
f_herdr()     { "$SCRIPT_DIR/../seat/herdr-ensure.sh" ensure --install >/dev/null 2>&1; }
# a2abridge (plan 278, proved 2026-11-12): `a2abridge-ensure.sh status` always exits 0, so this surface was
# green while the directory never rose — the engine's own installer writes `WantedBy=multi-user.target`, a
# target the user manager does not have, so an "enabled" unit is pulled in by nothing at boot. Judge the
# truth instead: no engine is a clean pass (the mesh is optional); an engine whose unit cannot boot, or
# whose directory is down, is broken. The mend is `ensure` WITHOUT --install: it repoints the boot target
# and starts the unit, and never downloads (a missing engine is `ensure --install`, the operator's word).
A2AB_BIN="${A2ABRIDGE_BIN:-$HOME/.a2abridge/bin/a2abridge}"
A2AB_UNIT="${YMIR_A2AB_UNIT:-$HOME/.config/systemd/user/a2abridge-directory.service}"
a2ab_fault() {  # prints the fault, or nothing when healthy
  [ -x "$A2AB_BIN" ] || return 0
  if [ -f "$A2AB_UNIT" ] && grep -qE '^WantedBy=multi-user\.target' "$A2AB_UNIT" 2>/dev/null; then
    printf 'the directory unit boots with multi-user.target, which a user manager never reaches — bin/bridge/a2abridge-ensure.sh ensure'
    return 0
  fi
  if command -v systemctl >/dev/null 2>&1 && [ -f "$A2AB_UNIT" ] \
     && ! systemctl --user is-active --quiet a2abridge-directory 2>/dev/null; then
    printf 'the directory unit is %s — bin/bridge/a2abridge-ensure.sh ensure' \
      "$(systemctl --user is-active a2abridge-directory 2>/dev/null || printf inactive)"
  fi
}
s_a2abridge() { [ -z "$(a2ab_fault)" ]; }

# agentroad (plan 303 §15.4, step 9): the road an agent is reached on, judged as a road. Three
# questions, each with a door that already owns the answer — a stale ready check, a relay that
# is not seated, and a bridge name that lies about its harness. No engine and no bridge is a
# clean pass: the mesh is optional, and a machine without it is not broken.
agentroad_fault() {
  local ready="$SCRIPT_DIR/../seat/backend.sh" relay="$SCRIPT_DIR/../bridge/ratatoskr-relay.sh"
  if [ ! -x "$ready" ]; then printf 'the backend door is missing — reinstall (bin/engine/ymir-install.sh)'; return 0; fi
  local rc=0 bound="${YMIR_EIR_BACKEND_BOUND:-90}"
  bounded "$bound" python3 "$SCRIPT_DIR/../seat/backends/door.py" list >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 124 ]; then
    printf 'the backend door did not list this machine in %s s — bin/seat/backend.sh list' "$bound"
    return 0
  fi
  if [ "$rc" != 0 ]; then
    printf 'the backend door cannot list this machine — bin/seat/backend.sh list'
    return 0
  fi
  if [ -x "$relay" ] && command -v systemctl >/dev/null 2>&1; then
    if ! systemctl --user is-active --quiet ratatoskr-relay 2>/dev/null \
       && ! systemctl --user is-enabled --quiet ratatoskr-relay 2>/dev/null; then
      printf 'the relay is not seated — bin/agents/eir-doctor.sh fix agentroad (writes AND enables it); by hand: bin/engine/units.sh write ratatoskr-relay && systemctl --user enable --now ratatoskr-relay'
      return 0
    fi
    # A unit that is enabled and FAILED is worse than one that is absent: it looks seated and
    # delivers nothing. Measured 2026-11-16 on a seat whose pinned runtime predated the script:
    # the unit ran `…/ymir-runtime/bin/bridge/ratatoskr-relay.sh`, which did not exist there.
    if systemctl --user is-failed --quiet ratatoskr-relay 2>/dev/null; then
      printf 'the relay unit is enabled but FAILED — journalctl --user -u ratatoskr-relay; a pinned runtime that predates the door is the usual cause (update the runtime, then systemctl --user restart ratatoskr-relay)'
      return 0
    fi
  fi
  # a bridge named brokk- that is not a pi agent is a lie about which harness is answering
  local ports="$HOME/.a2abridge/state"
  if [ -d "$ports" ]; then
    for d in "$ports"/brokk-*; do
      [ -d "$d" ] || continue
      if [ -r "$d/model" ] && [ "$(cat "$d/model" 2>/dev/null)" != pi ]; then
        printf 'a bridge named %s carries model %s — the wrapper names agents by harness and pane (RULES/44)' \
          "$(basename "$d")" "$(cat "$d/model" 2>/dev/null)"
        return 0
      fi
    done
  fi
}
s_agentroad() { [ -z "$(agentroad_fault)" ]; }
# The mend that CLEARS ITS OWN ROW (2026-11-20). This used to run `units.sh write` alone, which only
# WRITES the unit file: the row stayed red until someone enabled it by hand, so Eir reported a fault
# it could not mend and the hint it printed named the wrong command. The 'safe' class covers seating
# a house unit (config/surfaces.yaml: "re-seats the wake-and-return loop … never touches a live
# session"), so the mend writes the unit, enables it and starts it, then asks the row again.
f_agentroad() {
  local u="$SCRIPT_DIR/../engine/units.sh"
  [ -x "$u" ] || return 1
  "$u" write ratatoskr-relay >/dev/null 2>&1 || true
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user enable --now ratatoskr-relay >/dev/null 2>&1 \
      || systemctl --user start ratatoskr-relay >/dev/null 2>&1 || true
  fi
  s_agentroad
}
agentroad_detail() {
  local f; f="$(agentroad_fault)"
  if [ -n "$f" ]; then printf '%s' "$f"; else printf 'backend door answers · relay seated · no bridge name lies'; fi
}
f_a2abridge() { "$SCRIPT_DIR/../bridge/a2abridge-ensure.sh" ensure >/dev/null 2>&1; s_a2abridge; }
a2abridge_detail() {
  local f; f="$(a2ab_fault)"
  if [ -n "$f" ]; then printf '%s' "$f"
  elif [ -x "$A2AB_BIN" ]; then printf '%s · directory up' "$("$A2AB_BIN" version 2>/dev/null | head -1)"
  else printf 'engine absent (optional — bin/bridge/a2abridge-ensure.sh ensure --install)'; fi
}
# unitdrift (plan 278): an installed unit that still runs a value its source has retired. The adopt road
# moves a unit's paths onto the pin and keeps every argument, so the mail desk ran on a retired port through
# every update. The register declares what was retired; the mend re-seats exactly the drifted units.
s_unitdrift() { [ -x "$SCRIPT_DIR/../engine/units.sh" ] || return 0; "$SCRIPT_DIR/../engine/units.sh" drift >/dev/null 2>&1; }
f_unitdrift() {
  local n
  for n in $("$SCRIPT_DIR/../engine/units.sh" drift 2>/dev/null | awk -F'","' '/"DRIFT"/{gsub(/^ *"/,"",$1); print $1}' | sort -u); do
    "$SCRIPT_DIR/../engine/units.sh" write "$n" --render >/dev/null 2>&1 || return 1
  done
  s_unitdrift
}
unitdrift_detail() {
  "$SCRIPT_DIR/../engine/units.sh" drift 2>/dev/null | awk -F'","' 'NR>1{gsub(/^ *"/,"",$1); gsub(/"$/,"",$4); printf "%s%s: %s", (n++?"; ":""), $1, $4}'
}
# powercap: the CPU power limit drifts from the value the home holds for this machine (bin/fleet/power-cap.sh).
# Setting it needs root, so the row names the door that prints the one sudo line and never runs it. No value in the home, no
# writable limit (an AMD kernel without one) and a platform without RAPL all read as healthy: nothing is owed.
s_powercap() { [ -x "$SCRIPT_DIR/../fleet/power-cap.sh" ] || return 0; "$SCRIPT_DIR/../fleet/power-cap.sh" drift >/dev/null 2>&1; }
f_powercap() { s_powercap; }
powercap_detail() { "$SCRIPT_DIR/../fleet/power-cap.sh" drift 2>/dev/null; }
# A door's own status, read for its first complaint (plan 278: every broken row carries a reason). The
# doors print TOON rows; the first one that names a fault is the reason, with its quotes taken off.
door_reason() {  # <door> [args…]
  "$@" 2>&1 | grep -m1 -E 'ABSENT|absent|MISSING|missing|NOT |not |down|FAIL|stale|refus' \
    | sed -E 's/^ *//; s/"//g; s/,/ · /g' | cut -c1-200
}
s_hermes()    { [ -x "$SCRIPT_DIR/../engine/hermes-ensure.sh" ] && "$SCRIPT_DIR/../engine/hermes-ensure.sh" status >/dev/null 2>&1; }
f_hermes()    { "$SCRIPT_DIR/../engine/hermes-ensure.sh" ensure --install >/dev/null 2>&1; }
# The meeting ear's engine (whisper.cpp + a model); the MCP face + unit ride
# the fleet surface below. A seat that captures but transcribes elsewhere still
# passes (voxtype counts as an engine).
s_snotra()    { [ -x "$SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh" ] && "$SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh" status >/dev/null 2>&1; }
# The voice engines (whisper STT + piper TTS): a machine property, adopted or installed.
s_voice()     { [ -x "$SCRIPT_DIR/../voice/voice-ensure.sh" ] && "$SCRIPT_DIR/../voice/voice-ensure.sh" status >/dev/null 2>&1; }
f_voice()     { "$SCRIPT_DIR/../voice/voice-ensure.sh" ensure --install >/dev/null 2>&1; }
# The council of models (plan 92): its roster must exist in the home, or `logretta_sit`
# is a loud skip. The surface asks the ensure door, which never overwrites a stack.
s_council()   { [ -x "$SCRIPT_DIR/../pi/logretta-ensure.sh" ] && "$SCRIPT_DIR/../pi/logretta-ensure.sh" status >/dev/null 2>&1; }
f_council()   { "$SCRIPT_DIR/../pi/logretta-ensure.sh" ensure >/dev/null 2>&1; }
f_snotra()    { "$SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh" ensure --install >/dev/null 2>&1; }
s_sessrumnir(){ [ -x "$SCRIPT_DIR/../desktop/sessrumnir-ensure.sh" ] && "$SCRIPT_DIR/../desktop/sessrumnir-ensure.sh" status >/dev/null 2>&1; }
f_sessrumnir(){ "$SCRIPT_DIR/../desktop/sessrumnir-ensure.sh" ensure --install >/dev/null 2>&1; }
# Bilskirnir, the business hall (plan 259): healthy when its setup door's --check passes (agent home,
# soul, .env, dependencies); the repair is the door itself. A tree without the app is not owed it.
# The hall wherever it is (the split, 2026-11-19): this tree while it is here, else its own home, through the resolver.
_hall_dir(){ local d=""; app_dir bilskirnir d 2>/dev/null; printf '%s' "$d"; }
s_bilskirnir(){ local h; h="$(_hall_dir)"; [ -x "$h/setup.sh" ] || return 0; "$h/setup.sh" --check >/dev/null 2>&1; }
f_bilskirnir(){ local h; h="$(_hall_dir)"; [ -x "$h/setup.sh" ] && "$h/setup.sh" >/dev/null 2>&1; }
# The apps in their own homes (the split, plan 01, 2026-11-19): every app the registry gives a contract
# answers its own --check; an app still in Ymir's tree is on the legacy road and is not this surface's.
s_apps(){ [ -x "$ROOT/bin/apps/apps.sh" ] || return 0; "$ROOT/bin/apps/apps.sh" check >/dev/null 2>&1 || return 1; "$ROOT/bin/apps/apps.sh" preflight --all >/dev/null 2>&1 || return 1; "$ROOT/bin/apps/apps.sh" apparmor --check >/dev/null 2>&1 || return 1; "$ROOT/bin/apps/apps.sh" walls >/dev/null 2>&1; }
f_apps(){ [ -x "$ROOT/bin/apps/apps.sh" ] || return 0; "$ROOT/bin/apps/apps.sh" install --all >/dev/null 2>&1; [ "$ROOT/bin/apps/apps.sh" apparmor >/dev/null 2>&1 ] || true; }
# Hnoss — the design smithy's model door (2026-11-10). The MCP bridge is only as good as
# the door it reaches a model through; a hand-placed launcher plus a rail/BYOK mismatch
# made every design generation die silently. The ensure door seats the launcher and the
# pi MCP entry, and REFUSES a provider it has no door for instead of falling back.
s_hnoss()     { [ -x "$SCRIPT_DIR/../pi/hnoss-ensure.sh" ] && "$SCRIPT_DIR/../pi/hnoss-ensure.sh" status >/dev/null 2>&1; }
f_hnoss()     { "$SCRIPT_DIR/../pi/hnoss-ensure.sh" ensure >/dev/null 2>&1; }
# The boot law (2026-09-24): every role-owed program enabled and standing. The
# mend for a stopped boot IS the raise — re-materialize, re-enable, re-verify.
s_autoboot()  { [ -x "$SCRIPT_DIR/../engine/ymir-autoboot.sh" ] && "$SCRIPT_DIR/../engine/ymir-autoboot.sh" verify >/dev/null 2>&1; }
f_autoboot()  { [ -x "$SCRIPT_DIR/../fleet/fleet-ensure.sh" ] && "$SCRIPT_DIR/../fleet/fleet-ensure.sh" ensure >/dev/null 2>&1; }
# Hnitbjörg — the encrypted vault. The surface checks only that the tooling and
# the vault directory stand; a sealed vault is HEALTHY, not a fault to mend.
s_vault()     { [ -x "$SCRIPT_DIR/../vault/hnitbjorg-ensure.sh" ] && "$SCRIPT_DIR/../vault/hnitbjorg-ensure.sh" status >/dev/null 2>&1; }
# The ward (Rule 24): Vörðr's audit says whether this machine has a door above the floor.
# A green house with an open port is exactly the state that let a public tunnel answer
# 200 with no login for ten days (2026-10-18).
s_ward()      { [ -x "$SCRIPT_DIR/../ward/security-audit.sh" ] && "$SCRIPT_DIR/../ward/security-audit.sh" check --quiet >/dev/null 2>&1; }
f_ward()      { "$SCRIPT_DIR/../ward/harden.sh" apply --ssh-keys-perm >/dev/null 2>&1; }
f_vault()     { "$SCRIPT_DIR/../vault/hnitbjorg-ensure.sh" ensure --install >/dev/null 2>&1; }
# The vault's KEYS (plan 342): the secrets vault is locked to the owner's GitHub SSH
# keys, so the question is not "does the tooling stand" but "does THIS seat open it".
# Healthy means three things the re-lock door answers in one command: the vault opens
# with this seat's own SSH key, the declarations match what GitHub lists, and nothing in
# the clear is tracked under hodd/secrets. A seat with no vault at all is a clean pass —
# there is nothing here to lock. A legacy age.key or a plain .env is REPORTED in the
# detail line, never changed: retiring them is the operator's step, not a mend.
s_vaultkeys() {
  local r; r="$SCRIPT_DIR/../vault/vault-relock.sh"
  [ -x "$r" ] || return 0
  local h; h=""; ymir_home_root h 2>/dev/null || return 0
  [ -r "$h/hodd/secrets/platform.env.age" ] || return 0
  "$r" --check --quiet >/dev/null 2>&1
}
# Config permissions (plan 440 item 3, P-0183): a gate, home or seat config file that is
# group/world readable and holds a key-shaped value is a fault. The scan prints path and mode only.
s_secrets-perms() {
  local h; h=""; ymir_home_root h 2>/dev/null || true
  python3 "$SCRIPT_DIR/../ward/secrets_perms.py" ${h:+--home "$h"} --quiet >/dev/null 2>&1
}
f_secrets-perms() { return 1; }
secrets_perms_detail() {
  local h; h=""; ymir_home_root h 2>/dev/null || true
  python3 "$SCRIPT_DIR/../ward/secrets_perms.py" ${h:+--home "$h"} 2>&1 | head -3 | paste -sd';' -
}
# ── the house containers (plan 337): healthy = none unhealthy, DNS-broken or dead. No docker is a
# clean pass. The mend is house-mend.py: owned containers only, once an hour, never during a call.
s_containers() {
  command -v "${YMIR_DOCKER:-docker}" >/dev/null 2>&1 || return 0
  ! containers_broken | grep -q .
}
containers_broken() {
  python3 "$SCRIPT_DIR/../ward/house_probe.py" --only containers --json 2>/dev/null | python3 -c '
import json, sys
for r in json.load(sys.stdin):
    if r["kind"] in ("container_unhealthy", "container_dns"):
        print(r["target"] + ": " + r["detail"].replace(chr(34), chr(39)))' 2>/dev/null
}
f_containers() { python3 "$SCRIPT_DIR/../ward/house-mend.py" mend; }
# ── the project registry (plan 345.4). No registry is a clean pass; a forge that does not answer (exit 3)
# is not a finding. The rows are the operator's: never mended here.
s_projects() {
  local h; h=""; ymir_home_root h 2>/dev/null || return 0
  [ -r "$h/hodd/identity/projects.yaml" ] || return 0
  "$SCRIPT_DIR/../records/project.sh" --audit --quiet >/dev/null 2>&1 || return 1
  "$SCRIPT_DIR/../records/project.sh" --github >/dev/null 2>&1
  [ $? != 1 ]
}

# ── Gná — the mail desk (:8494, plan 193 §14) ────────────────────────────────
# Three named truths, and none of them may masquerade as another:
#   ok            the desk answers /health AND declares an account
#   unconfigured  the desk answers but has no account row — a NAMED, non-green
#                 state, because "no mail" is a claim such a desk cannot make
#   broken        the desk does not answer at all
# The fix is the installer; the ACCOUNT itself is the operator's word, never a mend.
GNA_DESK_PORT="${GNA_DESK_PORT:-8494}"
GNA_DESK_URL="${GNA_DESK_URL:-http://127.0.0.1:$GNA_DESK_PORT}"
mail_accounts_file() {  # the ONE resolver (Rule 04/07) — this file never guesses a home
  local h="${YMIR_HOME:-}"
  [ -n "$h" ] || ymir_home_root h 2>/dev/null || true
  printf '%s\n' "${h:+$h/hodd/memory/mail/accounts.yaml}"
}
mail_state() {  # prints ok | unconfigured | broken — the desk's own answer, never a guess
  local h
  h="$(curl -fsS -m 3 "$GNA_DESK_URL/health" 2>/dev/null)" || { printf 'broken'; return 0; }
  printf '%s' "$h" | python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("broken"); raise SystemExit
print("ok" if d.get("ok") and d.get("accounts") else "unconfigured")' 2>/dev/null || printf 'broken'
}
mail_grant_keys() {  # the vault KEY NAMES the declared account grants — never a value
  python3 - "$(mail_accounts_file)" <<'PY' 2>/dev/null
import sys, yaml
try:
    rows = (yaml.safe_load(open(sys.argv[1])) or {}).get("accounts") or []
except Exception:
    raise SystemExit(0)
for row in rows:
    if not (isinstance(row, dict) and row.get("id")):
        continue
    for k in ("grant", "client", "client_secret"):
        if row.get(k):
            print(row[k])
    break
PY
}
vault_has_key() {  # <KEY> — the NAME is asked, the value never leaves the vault
  "$ROOT/bin/vault/hodd.sh" names secrets/platform.env 2>/dev/null | grep -qx "$1"
}
mail_detail() {
  local st; st="$(mail_state)"
  case "$st" in
    broken)       printf 'no answer at %s/health — bash bin/mail/install.sh' "$GNA_DESK_URL" ;;
    unconfigured) printf 'the desk answers, but no account row in %s — nothing to read, and "no mail" cannot be said' "$(mail_accounts_file)" ;;
    *)            local k missing="" acc
                  acc="$(curl -fsS -m 3 "$GNA_DESK_URL/health" 2>/dev/null | python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    raise SystemExit
print(",".join(d.get("accounts") or []))' 2>/dev/null)"
                  for k in $(mail_grant_keys); do vault_has_key "$k" || missing="$missing $k"; done
                  if [ -n "$missing" ]; then
                    printf 'desk answers for %s at %s, but the declared grant names vault keys that are ABSENT:%s' \
                      "${acc:-no account}" "$GNA_DESK_URL" "$missing"
                  else
                    printf 'desk answers for %s at %s' "${acc:-no account}" "$GNA_DESK_URL"
                  fi ;;
  esac
}
s_mail()      { [ "$(mail_state)" = ok ]; }
# ── the allow-list (2026-11-12): only the models this operator approved run as Eindri ────────
# Broken when a seat still working, or a configured default (agents.yaml, pi's settings), names a
# model the list refuses. The mend is the operator's word (the list, a grant, or stopping the seat),
# never a rewrite by the doctor, so f_models only says where to look.
s_models()    { "$SCRIPT_DIR/../model/model-allow.sh" audit "$STATE" >/dev/null 2>&1; }
f_models()    { return 1; }
models_detail() {
  local out n
  if ! "$SCRIPT_DIR/../model/model-allow.sh" list >/dev/null 2>&1; then printf 'the allow-list does not read — bin/model/model-allow.sh list'; return; fi
  if "$SCRIPT_DIR/../model/model-allow.sh" list 2>/dev/null | sed -n 2p | grep -q unpoliced; then
    printf 'unpoliced — no allow-list at %s (template: config/models-allowed.yaml.example)' "$("$SCRIPT_DIR/../model/model-allow.sh" path)"; return
  fi
  out="$("$SCRIPT_DIR/../model/model-allow.sh" audit "$STATE" 2>/dev/null)"
  n="$(printf '%s\n' "$out" | sed -n '1s/.*\[\([0-9]*\)\].*/\1/p')"
  if [ "${n:-0}" = 0 ]; then printf 'every live seat and configured default is on the allow-list'
  else printf '%s off the allow-list: %s' "$n" "$(printf '%s\n' "$out" | sed -n '2,4p' | cut -d'"' -f2,6 | tr '"' '=' | paste -sd' ' -)"; fi
}
f_mail()      { [ -x "$ROOT/bin/mail/install.sh" ] && "$ROOT/bin/mail/install.sh" >/dev/null 2>&1; }
# The desktop shells (P8, 2026-09-24): the RESOLVER answers — app-local,
# workspace-hoisted, or the sibling package (bin/desktop/electron-lib.sh). ABSENT for
# an app the operator has installed is a FAILURE, never healthy: a desktop
# that cannot open must be reported red, not quietly green. Only a surface
# whose app dir is not installed at all — the recorded web-only decision — is
# skipped.
shell_surfaces() { printf '%s\n' hlidskjalf odrerir sessrumnir; }
s_shells() {
  local s dir state
  while IFS= read -r s; do
    dir=""
    app_dir "$s" dir 2>/dev/null || dir=""
    [ -n "$dir" ] || continue          # not installed — a deliberate web-only install
    state="$(electron_runtime_state "$dir" "$ROOT" "$(app_pkg "$s")" 2>/dev/null)"
    [ "$state" = ok ] || return 1      # absent OR partial: the shell cannot open
  done < <(shell_surfaces)
  return 0
}
f_shells() {
  # The healer MENDS: a gated postinstall is the ordinary case on npm 11+, and telling
  # the user to run the installer by hand was the fault this surface kept reporting
  # (2026-11-08: "electron are missing errors" after every update).
  if [ -x "$SCRIPT_DIR/../desktop/electron-ensure.sh" ]; then
    "$SCRIPT_DIR/../desktop/electron-ensure.sh" ensure --root "$ROOT" --quiet >/dev/null 2>&1 && return 0
  fi
  printf 'eir: the shells still need mending after electron-ensure — the row it printed names the road\n' >&2
  electron_remedy >&2
  return 1
}
if [ -z "${YMIR_ELECTRON_LIB_LOADED:-}" ] && [ -r "$SCRIPT_DIR/../desktop/electron-lib.sh" ]; then
  . "$SCRIPT_DIR/../desktop/electron-lib.sh"; YMIR_ELECTRON_LIB_LOADED=1
fi
# Graphics (P8): the DRM truth and the effective GPU policy. A host with a
# display but NO DRM card cannot render at all — that is a named failure, not
# a green row. On a headless box nothing renders anyway: healthy.
s_graphics() {
  if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then return 0; fi
  graphics_block --json 2>/dev/null | grep -qF '"cards":[{' || return 1
  return 0
}
f_graphics() {
  printf 'eir: a display is up but no DRM card is sensed — inspect the driver (bin/host/omarchy-sense.sh observe) and the kernel log\n' >&2
  return 1
}
if [ -z "${YMIR_GRAPHICS_LIB_LOADED:-}" ] && [ -r "$SCRIPT_DIR/../host/graphics-lib.sh" ]; then
  . "$SCRIPT_DIR/../host/graphics-lib.sh"; YMIR_GRAPHICS_LIB_LOADED=1
fi

# The well: the door answers AND the store is whole (Rule 20). A memory that
# shrank is a loss even while the bridge still serves — so the ward rides this
# surface, and the mend re-checks before rolling the checkpoint forward.
well_detail() {
  if { exec 3<>/dev/tcp/127.0.0.1/4602; } 2>/dev/null; then
    exec 3>&-
    printf 'engram :4602 answering\n'
  else
    printf 'door silent on :4602%s\n' "${ROLE:+ (role $ROLE: the well is the heart door)}"
  fi
}

s_well()      {
  # HONESTY (2026-10-21): this used to answer `ok` from the presence of two
  # scripts, never from the well itself — a green row while nothing listened on
  # :4602. Ask the port.
  { exec 3<>/dev/tcp/127.0.0.1/4602; } 2>/dev/null && { exec 3>&-; return 0; }
  return 1
}
f_well()      { "$SCRIPT_DIR/../records/mimir.sh" start >/dev/null 2>&1; "$SCRIPT_DIR/../records/well-guard.sh" record >/dev/null 2>&1; }

# MEMORY — the well's PRACTICE, not just its port (plan 136). `well` asks whether
# someone is listening; `memory` asks whether there is anything worth listening to:
# how big the store is, when it was last watered, last drunk from, last written as
# a day, and last pruned. A well that answers and is never fed is green on `well`
# and useless to the Allfather, which is exactly the failure this surface names.
# The measuring lives in bin/records/mimir.sh memory (one door, stdlib only), so a
# broken bridge still yields a report rather than a blank row.
memory_detail() {
  local out
  out="$("$SCRIPT_DIR/../records/mimir.sh" memory --line 2>/dev/null)"
  [ -n "$out" ] || { printf 'the memory door did not answer — bin/records/mimir.sh memory\n'; return 1; }
  printf '%s\n' "$out"
}
s_memory()    { "$SCRIPT_DIR/../records/mimir.sh" memory --check >/dev/null 2>&1; }
f_memory()    {
  # The mends are: raise the well, then let the grading pass run (it only annotates
  # and moves; it never lowers the count). A stale DAILY record is not something a
  # healer can write honestly — the row keeps saying so.
  "$SCRIPT_DIR/../records/mimir.sh" start >/dev/null 2>&1
  "$SCRIPT_DIR/../records/mimir.sh" grade --apply >/dev/null 2>&1
}
# MCP: the well door + the mesh wired into every harness present.
s_mcp() {
  local pi="$HOME/.pi/agent/mcp-adapter.json" oc="$ROOT/opencode.json"
  # The live MCP surfaces: the OpenCode config must bind the WELL DOOR (the gateway's
  # /mcp/well — engram is Völundr's engine only, 2026-11-10, and a direct engram server is a
  # leak that never reaches the heart), and the Pi config must parse and carry the fleet
  # servers. If the A2A mesh engine (a2abridge) is seated, its bridge must be wired too —
  # a seated engine with no bridge is the silent half; the deeper connection proof lives
  # in smoke_test.sh (2026-09-23). The other harnesses are read by the seating door.
  [ -f "$pi" ] || [ -f "$oc" ] || return 1
  if [ -f "$oc" ]; then grep -q '/mcp/well' "$oc" 2>/dev/null || return 1; fi
  if [ -x "$SCRIPT_DIR/../bridge/mcp-config.sh" ]; then
    "$SCRIPT_DIR/../bridge/mcp-config.sh" seat --check 2>/dev/null | grep -q 'direct engram' && return 1
  fi
  if [ -f "$pi" ]; then
    grep -q '"mcpServers"' "$pi" 2>/dev/null || return 1
    command -v python3 >/dev/null 2>&1 && ! python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$pi" 2>/dev/null && return 1
    if [ -x "$HOME/.a2abridge/bin/a2abridge" ]; then
      grep -q '"a2abridge"' "$pi" 2>/dev/null || return 1
    fi
  fi
  return 0
}
f_mcp()       {
  [ -x "$SCRIPT_DIR/../bridge/a2a-mcp.sh" ] && "$SCRIPT_DIR/../bridge/a2a-mcp.sh" install >/dev/null 2>&1
  [ -x "$SCRIPT_DIR/../bridge/mcp-config.sh" ] && "$SCRIPT_DIR/../bridge/mcp-config.sh" seat >/dev/null 2>&1
}
# Browser door (plan 373): every harness carries the Playwright MCP door (headless shell, isolated
# profile, stdio only). Red when the door is not seated for Claude, when the headless shell is
# missing, or when the seated command does not answer an MCP initialize within 40 s. A host with no
# Claude owes nothing. `bin/seat/playwright-mcp-launch.sh --check` names the fetch command.
browser_seated_cmd() {
  python3 - "$HOME/.claude.json" <<'PY' 2>/dev/null
import json, sys
try:
    e = (json.load(open(sys.argv[1])).get("mcpServers") or {}).get("playwright") or {}
except Exception:
    e = {}
print(e.get("command") or "")
PY
}
browser_state() {  # prints one word: absent | noshell | stale | silent | ok
  local cmd launch="$SCRIPT_DIR/../seat/playwright-mcp-launch.sh"
  cmd="$(browser_seated_cmd)"
  [ -n "$cmd" ] || { printf absent; return; }
  [ -x "$launch" ] && ! "$launch" --check >/dev/null 2>&1 && { printf noshell; return; }
  [ -x "$cmd" ] || { printf stale; return; }
  if printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"eir","version":"1"}}}' \
      | { cat; sleep 12; } | timeout 40 "$cmd" 2>/dev/null | head -c 4000 | grep -q protocolVersion; then printf ok; else printf silent; fi
}
s_browser() { command -v claude >/dev/null 2>&1 || return 0; [ "$(browser_state)" = ok ]; }
browser_detail() {
  command -v claude >/dev/null 2>&1 || { printf 'no claude on this host'; return 0; }
  case "$(browser_state)" in
    ok) printf 'the Playwright door answers (headless shell, isolated profile, stdio)' ;;
    absent) printf 'not seated for Claude — bin/bridge/mcp-config.sh seat' ;;
    noshell) printf 'no chrome-headless-shell — fetch it: npx playwright install chromium-headless-shell' ;;
    stale) printf 'seated at a path that does not exist (the pin lags) — bin/seat/armpin.sh, then bin/bridge/mcp-config.sh seat' ;;
    *) printf 'the door is seated but did not answer an MCP initialize in 40 s' ;;
  esac
}
f_browser() { [ -x "$SCRIPT_DIR/../bridge/mcp-config.sh" ] && "$SCRIPT_DIR/../bridge/mcp-config.sh" seat >/dev/null 2>&1; s_browser; }
# Huginn's web tools (plan 373): Firecrawl, SearXNG and the browser, as bin/fleet/huginn-web.sh reports them.
# A seat with no Firecrawl checkout and no borrow address owes nothing; one that has the stack and finds it
# down is red, and the mend is `huginn-web.sh up`.
huginn_owed() { [ -x "$SCRIPT_DIR/../fleet/huginn-web.sh" ] && { [ -f "${YMIR_FIRECRAWL_DIR:-$HOME/firecrawl}/docker-compose.yaml" ] || [ -n "${YMIR_FIRECRAWL_BORROW_URL:-}" ]; }; }
s_huginn() { huginn_owed || return 0; bash "$SCRIPT_DIR/../fleet/huginn-web.sh" status >/dev/null 2>&1; }
huginn_detail() {
  huginn_owed || { printf 'no Firecrawl stack on this seat, nothing borrowed'; return 0; }
  bash "$SCRIPT_DIR/../fleet/huginn-web.sh" status 2>/dev/null | awk -F'","' '/^  "/{gsub(/^ *"/,"",$1); gsub(/"$/,"",$4); printf "%s %s (%s); ", $1, $2, $4}' | cut -c1-200
}
f_huginn() { huginn_owed && bash "$SCRIPT_DIR/../fleet/huginn-web.sh" up >/dev/null 2>&1; s_huginn; }
# Harness: the Pi extensions are DEPLOYED away from this tree, so a copy cannot
# find bin/ by walking up — it reads the root recorded beside it (`.ymir-root`,
# written by bin/seat/valknut-load.sh, resolved by .pi/extensions/lib/ymir-home.ts).
# A record with no live root means every `${root}/bin/…` they exec is a path that
# does not exist: the Gná arm child dies at 127 before its first poll, no
# state/.watch.heartbeat is ever written, and the watch is dead while every file
# listing looks correct. Absent extensions are healthy — nothing to resolve.
PI_EXT_HOME="${PI_EXT_HOME:-$HOME/.pi/agent/extensions}"
s_harness() {
  [ -d "$PI_EXT_HOME" ] || return 0
  [ -n "$(ls "$PI_EXT_HOME"/*.ts 2>/dev/null)" ] || return 0
  [ -r "$PI_EXT_HOME/.ymir-root" ] || return 1
  local line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    [ -x "$line/bin/pi/syn-watch-arm.sh" ] && return 0
  done <"$PI_EXT_HOME/.ymir-root"
  return 1
}
f_harness()   { [ -x "$SCRIPT_DIR/../seat/valknut-load.sh" ] && "$SCRIPT_DIR/../seat/valknut-load.sh" --pi >/dev/null 2>&1 && s_harness; }
# The pi door must be what `pi` resolves to (2026-11-12): a hand-started pi that bypasses it loads two
# extension homes and refuses all of them. A host with no pi is healthy. Eir mends it by seating the
# installer's PATH block (the operator's shell picks it up at its next login).
# The override has its OWN name (2026-12-14): it was YMIR_PI_DOOR, the very variable the door exports as its verdict
# (`pass`) into every pi it starts, so Eir run from inside a pi compared `pi` with the path "pass" and called the
# door broken. YMIR_PI_DOOR stays the door's mark (read by _pirun_rows below); YMIR_PI_DOOR_BIN moves the path.
_pidoor_dst() { printf '%s' "${YMIR_PI_DOOR_BIN:-$HOME/.pi/agent/bin/pi}"; }
# The operator's shell is the judge, not Eir's own PATH: Eir runs from a timer or a non-interactive ssh, which
# never reads ~/.bashrc, so it called the door "not first" on both machines while their shells already had it
# first (plan 275, 2026-11-12). Its own PATH passing is enough; else an interactive shell is asked.
_pidoor_shell_pi() { timeout 10 "${SHELL:-bash}" -ic 'command -v pi' 2>/dev/null </dev/null | tail -1; }
s_pidoor() {
  command -v pi >/dev/null 2>&1 || return 0
  local got want; got="$(command -v pi)"; want="$(_pidoor_dst)"
  [ -x "$want" ] || return 1
  [ "$got" = "$want" ] && return 0
  [ "$(_pidoor_shell_pi)" = "$want" ]
}
pidoor_detail() {
  command -v pi >/dev/null 2>&1 || { printf 'no pi on this host'; return 0; }
  local got want; got="$(command -v pi)"; want="$(_pidoor_dst)"
  if [ "$got" = "$want" ] && [ -x "$want" ]; then printf 'pi resolves to the one-home door (%s)' "$want"
  elif [ -x "$want" ] && [ "$(_pidoor_shell_pi)" = "$want" ]; then printf 'the operator'"'"'s shell resolves pi to the one-home door (%s)' "$want"
  else printf '`pi` resolves to %s, not the door %s — bin/seat/harness-extensions-install.sh seats the PATH block (YMIR_PI_DOOR_PATH=print shows it)' "$got" "$want"; fi
}
f_pidoor() { [ -x "$SCRIPT_DIR/../seat/harness-extensions-install.sh" ] && "$SCRIPT_DIR/../seat/harness-extensions-install.sh" >/dev/null 2>&1; s_pidoor; }
# Which pi ACTUALLY ran (2026-11-19). `pidoor` asks what a shell would resolve; this asks the running
# processes. Measured: the pi that held the helm was mise's own install (exe …/mise/installs/pi/…), started
# around the door, so it loaded two extension trees. The door marks every pi it starts with YMIR_PI_DOOR in
# that process's environment and writes its last run to <state>/ymir/pi-door.last. A live pi without the
# mark is NAMED, with its pid and binary. No pi running is healthy. Eir cannot mend a running process: the
# remedy is to restart that pi from a shell whose `pi` is the door (the pidoor surface seats it).
_pirun_rows() {  # pid<TAB>exe<TAB>via — one row per live pi this user runs
  local p exe via
  for p in $(pgrep -u "$(id -u)" -x pi 2>/dev/null); do
    exe="$(readlink "/proc/$p/exe" 2>/dev/null)"; [ -n "$exe" ] || exe="?"
    via="$(tr '\0' '\n' <"/proc/$p/environ" 2>/dev/null | sed -n 's/^YMIR_PI_DOOR=//p' | head -1)"
    printf '%s\t%s\t%s\n' "$p" "$exe" "${via:-bypassed}"
  done
}
s_pirun() {
  local rows; rows="$(_pirun_rows)"
  [ -n "$rows" ] || return 0
  ! printf '%s\n' "$rows" | awk -F'\t' '$3=="bypassed"{f=1} END{exit !f}'
}
pirun_detail() {
  local rows last by
  rows="$(_pirun_rows)"
  last="$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/ymir/pi-door.last" 2>/dev/null | head -1)"
  if [ -z "$rows" ]; then printf 'no pi is running%s' "${last:+ · last door run: $last}"; return 0; fi
  by="$(printf '%s\n' "$rows" | awk -F'\t' '$3=="bypassed"{printf "%spid %s ran %s around the door", (n++?"; ":""), $1, $2}')"
  if [ -n "$by" ]; then
    printf '%s — restart it from a shell whose pi is the door (%s)' "$by" "$(_pidoor_dst)"
  else
    printf '%s' "$(printf '%s\n' "$rows" | awk -F'\t' '{printf "%spid %s ran %s through the door (%s)", (n++?"; ":""), $1, $2, $3}')"
  fi
}
f_pirun() { s_pirun; }
# Claude hooks (2026-11-10): every Claude seat in the fleet carries THREE user-scope hooks, seated
# by bin/seat/harness-extensions-install.sh — the AGENTS.md loader (Claude reads CLAUDE.md, never
# a project's AGENTS.md), the Eindri-only PreToolUse (Claude must never spawn its own subagents),
# and the global Gná arm (a seat in any project takes a wake). A host with no Claude is healthy:
# nothing to wire. A Claude present with a stale or absent entry is a NAMED failure.
# THE CLAUDE SECTION ALONE, BOUNDED (2026-12-13): the whole installer judges every harness, and this surface reads
# only the claude rows. Under load the full --check took 126-168 s, run up to three times a mend, so
# `mend:claudehooks` outlived Gróa's 300 s cap every night.
CLAUDE_HOOKS_BOUND="${YMIR_EIR_CLAUDE_BOUND:-120}"
claude_hooks_check() {
  bounded "$CLAUDE_HOOKS_BOUND" "$SCRIPT_DIR/../seat/harness-extensions-install.sh" --check --only claude 2>/dev/null
}
s_claudehooks() {
  command -v claude >/dev/null 2>&1 || return 0
  [ -x "$SCRIPT_DIR/../seat/harness-extensions-install.sh" ] || return 1
  local out rc
  out="$(claude_hooks_check)"; rc=$?
  [ "$rc" = 124 ] && return 1     # no answer is not health
  ! printf '%s\n' "$out" | grep -q '"claude-[^"]*","stale"'
}
# The detail names the rows the installer's own --check calls stale (it used to print a fixed
# sentence whatever the state, so a red row never said what was red).
claudehooks_detail() {
  command -v claude >/dev/null 2>&1 || { printf 'no claude on this host'; return 0; }
  local door="$SCRIPT_DIR/../seat/harness-extensions-install.sh" out stale
  [ -x "$door" ] || { printf 'the installer is missing (bin/seat/harness-extensions-install.sh)'; return 0; }
  local rc
  out="$(claude_hooks_check)"; rc=$?
  [ "$rc" = 124 ] && { printf 'the check did not answer in %s s — bin/seat/harness-extensions-install.sh --check --only claude' "$CLAUDE_HOOKS_BOUND"; return 0; }
  stale="$(printf '%s\n' "$out" | awk -F'","' '/"claude-[^"]*","stale"/{gsub(/^ *"/,"",$1); printf "%s%s", (n++?", ":""), $1}')"
  if [ -n "$stale" ]; then
    printf 'stale: %s — bin/seat/harness-extensions-install.sh (a pinned runtime that lags origin is the usual cause: bin/seat/armpin.sh)' "$stale"
  else
    printf 'the Claude hooks: AGENTS.md · Eindri-only · NDA-write (the global Gná arm is opt-in)'
  fi
}
# Nornir (plan 365): every job judged on the seat that owns it. Red only for LATE, FAILED, DOWN or DARK; a job
# that runs elsewhere and ran fine is green. A host with no schedule owes nothing.
# headset (plan 353): a Bluetooth headset stuck in headset mode with no call, or with no music profile at all.
s_headset() { [ -x "$SCRIPT_DIR/../voice/headset.sh" ] || return 0; bash "$SCRIPT_DIR/../voice/headset.sh" check >/dev/null 2>&1; }
f_headset() { bash "$SCRIPT_DIR/../voice/headset.sh" fix; }
s_nornir() { [ -x "$SCRIPT_DIR/../time/nornir-status.sh" ] || return 0; bash "$SCRIPT_DIR/../time/nornir-status.sh" --json >/dev/null 2>&1; }
nornir_detail() { bash "$SCRIPT_DIR/../time/nornir-status.sh" 2>/dev/null | awk -F'","' '/^  "(LATE|FAILED|DOWN|DARK)"/{n++; if(n<=2){gsub(/^  "/,"",$1); printf "%s %s — %s; ", $1, $4, $5}} /^needs:/{t=$0} END{print (n? t : "every job is where it should be")}' | cut -c1-240; }
# The nightly pair (plan 350 C; the Allfather, 2026-11-22: "all users get Gróa running on a cron job every
# night, and Eir after"). Red when the pair is not seated, when the last night failed (a stage hung, a door
# was missing, Gróa failed outright), or when no night has run for 36 hours. The mend re-seats the pair.
s_renewal() { [ -x "$SCRIPT_DIR/groa-agent/renewal-check.sh" ] && "$SCRIPT_DIR/groa-agent/renewal-check.sh" >/dev/null 2>&1; }
renewal_detail() { "$SCRIPT_DIR/groa-agent/renewal-check.sh" --detail 2>/dev/null || true; }
f_renewal() { [ -x "$SCRIPT_DIR/groa-agent/seat.sh" ] && bash "$SCRIPT_DIR/groa-agent/seat.sh" --quiet >/dev/null 2>&1; s_renewal; }
# Housewatch — the guardian's timer seated from the unit register (plan 444, P-0046). A host
# with no user service manager owes no unit (a clean pass, RULES/05/25).
s_housewatch() {
  command -v systemctl >/dev/null 2>&1 || return 0
  systemctl --user is-enabled --quiet housewatch.timer 2>/dev/null || return 1
  systemctl --user is-active --quiet housewatch.timer 2>/dev/null || return 1
}
f_housewatch() {
  command -v systemctl >/dev/null 2>&1 || return 0
  "$SCRIPT_DIR/../engine/units.sh" write housewatch >/dev/null 2>&1 \
    && systemctl --user enable --now housewatch.timer >/dev/null 2>&1 && s_housewatch
}
housewatch_detail() {
  command -v systemctl >/dev/null 2>&1 || { printf 'no systemd user manager on this seat'; return 0; }
  local en ac
  en="$(systemctl --user is-enabled housewatch.timer 2>/dev/null || true)"
  ac="$(systemctl --user is-active housewatch.timer 2>/dev/null || true)"
  printf 'housewatch.timer %s/%s — bin/engine/units.sh write housewatch' "${en:-not-found}" "${ac:-inactive}"
}
f_claudehooks() { [ -x "$SCRIPT_DIR/../seat/harness-extensions-install.sh" ] && bounded "$CLAUDE_HOOKS_BOUND" "$SCRIPT_DIR/../seat/harness-extensions-install.sh" --only claude >/dev/null 2>&1 && s_claudehooks; }
# OpenCode launch shape (plan 262): OpenCode v2's interactive TUI takes --prompt and --auto but not --model,
# and a release that drops either flag kills every OpenCode worker in its pane. The surface reads
# `opencode --help` through the launcher's own check, so a drifted TUI is a red surface, not a dead
# pane. A host with no OpenCode owes nothing.
s_opencode() {
  command -v opencode >/dev/null 2>&1 || return 0
  [ -x "$SCRIPT_DIR/../seat/opencode-launcher.sh" ] || return 1
  "$SCRIPT_DIR/../seat/opencode-launcher.sh" check >/dev/null 2>&1
}
f_opencode() { s_opencode; }   # nothing here can mend an upstream flag: the finding names it for the Allfather
# Arm: Sýn as a SERVICE (plan 58, Phase 2) — one standing watcher per home that
# idles when no session is seated, never retires with one. The surface is the
# arm's own door (bin/pi/syn-watch.sh): a live lease with a fresh heartbeat is
# healthy whether a session is up (state=up) or none is (state=idle). A missing
# or stale arm is a NAMED failure — command merges and a blind turn end are what
# a dead watch costs — and the mend is to seat the service again.
s_arm()      { [ -x "$SCRIPT_DIR/../pi/syn-watch.sh" ] && "$SCRIPT_DIR/../pi/syn-watch.sh" status >/dev/null 2>&1; }
f_arm()      { [ -x "$SCRIPT_DIR/../pi/syn-watch.sh" ] && "$SCRIPT_DIR/../pi/syn-watch.sh" start >/dev/null 2>&1 && s_arm; }
# armpin (plan 257 H8): the pinned runtime is current with origin, and every surface that
# supervises — the arm service, its clients, Rödd's window and her tool server — executes
# from it. bin/seat/armpin.sh is the judge; the mend moves the pin (runtime-deploy.sh),
# which restarts and proves the units, then the judge is asked again.
s_armpin()   { [ -x "$SCRIPT_DIR/../seat/armpin.sh" ] && "$SCRIPT_DIR/../seat/armpin.sh" check >/dev/null 2>&1; }
f_armpin()   { [ -x "$SCRIPT_DIR/../engine/runtime-deploy.sh" ] && "$SCRIPT_DIR/../engine/runtime-deploy.sh" >/dev/null 2>&1; s_armpin; }
# runtimepin (plan 269): EVERY Ymir systemd unit and desktop launcher on this machine runs from the pinned
# runtime and is in the one register (config/units.yaml). armpin judges the pin's age and the arm; this
# judges the whole fleet of units — one in a working tree is the fault the pre-push ward `runtime-pinned`
# refused a collaborator's push for. The mend is the one writer: bin/engine/units.sh write.
#
# APPENDED 2026-11-15 (plan 292): the units being on the pin says nothing about the pin being CURRENT.
# On the heart the pin stood 75 commits behind main for 28 days and sixteen rows died with 127 while this
# surface stayed green, because it only asked whether the units pointed at the pin. So the surface now also
# asks bin/engine/pin-refresh.sh --check: red when the pin is behind main, absent, or dirty. The pin is a
# surface, and a stale pin is a red one.
s_runtimepin() {
  [ -x "$SCRIPT_DIR/../engine/units.sh" ] && "$SCRIPT_DIR/../engine/units.sh" check >/dev/null 2>&1 || return 1
  local d="$SCRIPT_DIR/../engine/pin-refresh.sh"
  [ -x "$d" ] || return 0            # an older tree: judge the units only, as before
  "$d" --check --quiet >/dev/null 2>&1
}
# The row's reason, in one line: the units first, then the pin's own verdict. This used to print
# "every unit and launcher is on the pin" while the row was RED, because since 2026-11-15 the row also
# asks pin-refresh — a surface that says all is well beside a red row is the lie this whole mend is
# about (measured 2026-11-20: the pin stood 28 commits behind main, and the detail said nothing).
runtimepin_detail() {
  local comps pin
  comps="$("$SCRIPT_DIR/../engine/units.sh" check 2>&1 | grep -E 'OFF-PIN|UNREGISTERED|ABSENT' | head -2 | tr -d '"' | paste -sd';' -)"
  [ -n "$comps" ] || comps="every unit and launcher is on the pin"
  comps="$comps$(runtimepin_candidate)"
  if [ -x "$SCRIPT_DIR/../engine/pin-refresh.sh" ] \
     && ! "$SCRIPT_DIR/../engine/pin-refresh.sh" --check --quiet >/dev/null 2>&1; then
    pin="$("$SCRIPT_DIR/../engine/pin-refresh.sh" --check 2>/dev/null | awk -F'","' '/"detail"/ { v=$2; gsub(/"$/,"",v); printf "%s", v; exit }')"
    comps="$comps · ${pin:-the pin is not current — bin/engine/pin-refresh.sh}"
  fi
  printf '%s' "$comps"
}
# the pin on the marked candidate is healthy and says so (plan 434): " · candidate: on candidate <b> since …"
runtimepin_candidate() {
  local c="$SCRIPT_DIR/../engine/runtime-candidate.sh" line=""
  [ -x "$c" ] && line="$("$c" head 2>/dev/null | tr -d '"')"
  [ -z "$line" ] || printf ' · %s' "${line#candidate: }"
}
# An UNREGISTERED unit is cleared only by a row in config/units.yaml: no writer adds one. When that is the whole
# red (nothing off the pin, the pin current) the mend says so at once; it used to install the pin's whole
# dependency closure first and run past Gróa's 300 s cap, then stay red.
runtimepin_unmendable() {
  local units="$SCRIPT_DIR/../engine/units.sh" d="$SCRIPT_DIR/../engine/pin-refresh.sh" out
  [ -x "$units" ] || return 1
  out="$("$units" check 2>/dev/null)"
  printf '%s\n' "$out" | grep -q '"UNREGISTERED"' || return 1
  printf '%s\n' "$out" | grep -qE '"(OFF-PIN|ABSENT)"' && return 1
  [ ! -x "$d" ] || "$d" --check --quiet >/dev/null 2>&1
}
f_runtimepin() {
  runtimepin_unmendable && return 1
  [ -x "$SCRIPT_DIR/../engine/runtime-seat.sh" ] || return 1
  "$SCRIPT_DIR/../engine/runtime-seat.sh" >/dev/null 2>&1
  # The refresher refuses when this seat runs FROM the pin (a copy inside the pin proves nothing about
  # the pin); that refusal is the honest answer, and the surface then stays red rather than claiming green.
  local d="$SCRIPT_DIR/../engine/pin-refresh.sh"
  [ -x "$d" ] && "$d" --quiet >/dev/null 2>&1
  s_runtimepin
}
# roddhelm: the lease names a known holder role, the room is writable, and the
# drain door answers (plan 254 B6). The check is rodd-helm.sh --check; there is
# no safe auto-mend — a role is the holder's declaration, never invented.
s_roddhelm() { [ -x "$SCRIPT_DIR/../voice/rodd-helm.sh" ] && "$SCRIPT_DIR/../voice/rodd-helm.sh" --check >/dev/null 2>&1; }
f_roddhelm() { s_roddhelm; }
# Lock: absent, or held by a live pid.
s_lock() {
  local f="$STATE/.lock" pid
  [ -r "$f" ] || return 0
  pid="$(tr -d '[:space:]' <"$f" 2>/dev/null || true)"
  [ -n "$pid" ] || return 0
  kill -0 "$pid" 2>/dev/null
}
f_lock() {
  local f="$STATE/.lock" pid
  if [ -r "$f" ]; then
    pid="$(tr -d '[:space:]' <"$f" 2>/dev/null || true)"
    if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
      rm -f "$f" "$STATE/.lock-path"
      # A stale arm marker with no live session would silence the turn-end guard.
      rm -f "$STATE/.supervision-armed" "$STATE/.watch.heartbeat"
    fi
  fi
}
s_migrations(){ [ ! -x "$SCRIPT_DIR/../engine/ymir-migrate.sh" ] || "$SCRIPT_DIR/../engine/ymir-migrate.sh" status >/dev/null 2>&1; }

# Gates: the delivery hook that is INSTALLED, not the installer that is right.
# `fixes-guard.sh --install` was fixed on 2026-10-20 to judge the PUSHING worktree
# (`git rev-parse --show-toplevel`) instead of the checkout that installed it — but
# the hook already seated on this machine kept the old shape, so for four days every
# push from a Yggdrasil worktree was judged against the main tree, and a branch that
# had regenerated its register was still refused (measured 2026-10-24). A mend that
# is not re-seated is not a mend: this surface checks the artifact, not the script.
#
# APPENDED 2026-11-20 (the same fault, found by looking at the artifact). The install copied
# `.githooks/pre-push` into `<git-dir>/hooks`, where the hook's own `dirname $BASH_SOURCE/..`
# answered `.git` — a directory with no `bin/gates/guards.sh` — so the seated hook skipped EVERY
# ward while this row asked only whether its text carried a string the shipped hook had since
# dropped: red for ever, and the gate itself ran nothing. The row now judges the INSTALL:
# `core.hooksPath` (git's own answer, `git rev-parse --git-path hooks`) must seat a pre-push that
# IS the shipped text, or a hook that still judges the pushing worktree, runs the wards and gates
# the branch. A copy that has drifted from `.githooks/pre-push` is a stale gate, not a pass.
_gates_hook() {  # <result-var> — the pre-push hook git actually consults
  local hooks
  # `git rev-parse --git-path hooks` answers `core.hooksPath` when it is set (relative to the
  # pushing worktree) and `<git-dir>/hooks` otherwise, so one call covers both install roads.
  hooks="$(cd "$ROOT" 2>/dev/null && git rev-parse --git-path hooks 2>/dev/null)" || return 1
  [ -n "$hooks" ] || return 1
  case "$hooks" in /*) ;; *) hooks="$ROOT/$hooks" ;; esac
  printf -v "${1:?}" '%s' "$hooks/pre-push"
}
_gates_shipped() { printf '%s' "$ROOT/.githooks/pre-push"; }
# the SOURCE clone (where a person and the workers commit) is not the tree Eir runs from: the pin's green hooks said
# nothing about it, and a clone with no hooksPath met no gate at all (P-0137).
_source_clone() { printf '%s' "${YMIR_REPO:-$HOME/ymir}"; }
_source_unhooked() {
  local src; src="$(_source_clone)"
  [ -d "$src/.git" ] && [ -r "$src/.githooks/pre-push" ] && ! [ "$src" -ef "$ROOT" ] || return 1
  ! git -C "$src" config --get core.hooksPath >/dev/null 2>&1
}
_source_seat() { if _source_unhooked; then git -C "$(_source_clone)" config core.hooksPath .githooks; fi; }
s_gates() {
  local h shipped hp
  ! _source_unhooked || return 1
  shipped="$(_gates_shipped)"
  [ -r "$shipped" ] || return 0        # a tree that ships no hook owes none
  _gates_hook h || return 1
  [ -x "$h" ] || return 1
  # the shipped text IS the gate — seated by hooksPath, or copied where the config cannot be set
  cmp -s "$h" "$shipped" && return 0
  # another hooks dir on purpose (a shared or vendored one): then the hook must still do the work
  hp="$(cd "$ROOT" 2>/dev/null && git config --get core.hooksPath 2>/dev/null)" || true
  [ -n "$hp" ] || return 1
  grep -q 'git rev-parse --show-toplevel' "$h" 2>/dev/null || return 1
  grep -q 'bin/gates/guards.sh' "$h" 2>/dev/null || return 1
  grep -q 'branch-current.sh' "$h" 2>/dev/null || return 1
}
f_gates() {
  _source_seat || return 1
  bash "$SCRIPT_DIR/../gates/guards/fixes-guard.sh" --install >/dev/null 2>&1 || return 1
  s_gates
}
gates_detail() {
  local h shipped
  shipped="$(_gates_shipped)"
  if _source_unhooked; then printf 'the source clone seats no git hooks, so nothing gates a commit there — bin/agents/eir-doctor.sh fix gates'; return 0; fi
  if ! _gates_hook h; then printf 'this checkout cannot name its hooks directory — git cannot answer here'; return 0; fi
  if [ ! -x "$h" ]; then printf 'no pre-push hook is installed at %s — bin/gates/guards/fixes-guard.sh --install' "${h#"$ROOT"/}"; return 0; fi
  if cmp -s "$h" "$shipped"; then printf 'the shipped pre-push hook is seated (%s) — the pushing worktree runs its own wards' "${h#"$ROOT"/}"; return 0; fi
  if s_gates; then printf 'a pre-push hook in another hooks directory is seated (%s) and still runs the wards' "${h#"$ROOT"/}"; return 0; fi
  printf 'the installed hook at %s has drifted from .githooks/pre-push — bin/gates/guards/fixes-guard.sh --install' "${h#"$ROOT"/}"
}
# The gate pack (plan 372): every app repository carries Ymir's gates, byte for byte, at a revision Ymir's HEAD has
# not moved past. Read-only: re-seating is a pull request per repository (bin/gates/pack.sh seat), never a mend here.
# ONE reading for the verdict and the row's words: each asks GitHub once per app repository (93 s under load).
s_gatepack() { GATEPACK_OUT="$(bounded 120 bash "$SCRIPT_DIR/../gates/pack.sh" status 2>/dev/null)"; }
gatepack_detail() {
  [ -n "${GATEPACK_OUT:-}" ] || { printf 'the gate pack gave no answer in 120 s — bin/gates/pack.sh status'; return 0; }
  printf '%s\n' "$GATEPACK_OUT" \
    | awk -F'"' '/^  "/ && $4 != "current" {printf "%s%s %s", sep, $2, $4; sep="; "} /^verdict:/ {v=$0} END {if (sep) printf " — bin/gates/pack.sh status"; else print v}'
}
f_migrations(){ [ -x "$SCRIPT_DIR/../engine/ymir-migrate.sh" ] && "$SCRIPT_DIR/../engine/ymir-migrate.sh" apply >/dev/null 2>&1; }
# Hoard: private data sits under the hoard, and .ymir-layout.yaml tells the truth.
# Two failures this catches: (1) a declared layout path that does not exist — a
# stale map is what lets private work land outside the hoard; (2) a flat
# $YMIR_HOME/{identity,data,docs,secrets,tenants} duplicate beside hodd/ — the
# drift that RULES/04-hoard.md (correction 2026-09-17) forbids.
_hoard_root() { local r; if [ -x "$SCRIPT_DIR/../vault/hoard-lib.sh" ]; then . "$SCRIPT_DIR/../vault/hoard-lib.sh"; hoard_root r; printf '%s' "$r"; else printf '%s' "${YMIR_HOARD:-$YMIR_HOME/hodd}"; fi; }

# THE FOUR SHELVES (plan 331.3): hodd/ the record, life/ the operator's own material, state/ runtime
# state, config/ settings. Three refusals, each printed as ONE line — "<path> · <rule>" — so the fault is
# named by path and rule, never only by a red row. Empty output means the shelves hold their own kind.
#   1. a runtime artefact inside hodd/   (a REAL old `hodd/state`, or a pid/sock/lock/lease/woke/launch file)
#   2. the operator's material in the record  (a REAL $hodd/life, or a topic left under $hodd/workspaces/)
#   3. a layout naming a path that does not exist (every key under `layout:` in .ymir-layout.yaml)
# The one-cycle links hoard/life -> ../life and hoard/state -> ../state are the compatibility shim, never a
# fault. The well's own database files (kaia.engram-wal/-shm) are the record's, not runtime, and pass.
hoard_refusals() {
  local h; h="$(_hoard_root)"
  [ -d "$h" ] || return 0
  local f t lay k p
  # 1. runtime in the record
  if [ -d "$h/state" ] && [ ! -L "$h/state" ]; then
    printf '%s · %s\n' "$h/state" "runtime state inside the record — it belongs in \$YMIR_HOME/state (plan 331; migration 0026 moves it)"
  fi
  while IFS= read -r f; do
    [ -n "$f" ] && printf '%s · %s\n' "$f" "a runtime artefact inside the record — runtime belongs in \$YMIR_HOME/state (plan 331)"
  done < <(find "$h" \( -path "$h/secrets" -o -path "$h/state" -o -path "$h/life" -o -name .git \) -prune -o -type f \
             \( -name '*.pid' -o -name '*.sock' -o -name '*.lock' -o -name '*.lease' -o -name '*.woke' -o -name '*.launch.sh' \
                -o -name '*.status' -o -name '.status' \) \
             -print 2>/dev/null | head -20)
  # 1b. the retired identity-save shelf (plan 442, P-0197)
  if [ -d "$h/saves/assistant" ] && [ -n "$(ls -A "$h/saves/assistant" 2>/dev/null)" ]; then
    printf '%s · %s\n' "$h/saves/assistant" "a retired shelf inside the record — archive it to \$YMIR_HOME/state/retired/saves and remove it from the tree (plan 442)"
  fi
  # 2. the operator's own material in the record
  if [ -d "$h/life" ] && [ ! -L "$h/life" ]; then
    printf '%s · %s\n' "$h/life" "the operator's own material inside the record — it belongs in \$YMIR_HOME/life (plan 331; migration 0026 moves it)"
  fi
  for t in personal work marketing meetings outreach; do
    if [ -d "$h/workspaces/$t" ] && [ -n "$(ls -A "$h/workspaces/$t" 2>/dev/null)" ]; then
      printf '%s · %s\n' "$h/workspaces/$t" "the operator's own material inside the record — it belongs in \$YMIR_HOME/life/$t (plan 331; migration 0026 moves it)"
    fi
  done
  # 3. a map that names a path that does not exist
  lay="$YMIR_HOME/.ymir-layout.yaml"
  if [ -f "$lay" ]; then
    while IFS='|' read -r k p; do
      [ -n "$p" ] || continue
      p="${p//\$YMIR_HOME/$YMIR_HOME}"
      case "$p" in /*) ;; *) p="$YMIR_HOME/$p" ;; esac
      [ -d "$p" ] || printf '%s · %s\n' "$lay" "layout key '$k' names $p, which does not exist — a stale map is how work lands outside its shelf (plan 331, Rule 21)"
    done < <(sed -nE 's/^  ([a-z_]+): "([^"]+)".*/\1|\2/p' "$lay")
  fi
  return 0
}

s_hoard() {
  local h; h="$(_hoard_root)"
  [ -d "$h" ] || return 1
  [ -z "$(hoard_refusals)" ] || return 1
    local lay="$YMIR_HOME/.ymir-layout.yaml" k p rp maproot
    if [ -f "$lay" ]; then
      # A path naming the SAME home under another root is not foreign: a substrate
      # THE MAP MUST DESCRIBE *THIS* MACHINE. The previous code RETRIED a foreign path
      # under this root, which made a map naming another computer pass as 'ok' —
      # masking the very fault this surface exists to catch (measured 2026-10-13:
      # .ymir-layout.yaml pointed at an absolute per-user home for every path, and this
      # surface still reported 'ok'). A foreign map is now a FAILURE.
      maproot="$(sed -nE 's/^git_repo: "([^"]+)".*/\1/p' "$lay" 2>/dev/null | head -1)"
      if [ -n "$maproot" ] && [ "$maproot" != "$YMIR_HOME" ]; then
        return 1   # the map names another machine's home — regenerate it on this one
      fi
      for k in config secrets identity workspaces memory smidja state data; do
        p="$(sed -nE "s/^  $k: \"([^\"]+)\".*/\1/p" "$lay" | head -1)"
        [ -n "$p" ] || continue
        if [ "${p#/}" != "$p" ]; then [ -d "$p" ] || return 1
        else [ -d "$YMIR_HOME/$p" ] || return 1; fi
      done
    fi
  # STATE LIVES IN THE HOME AND NOWHERE ELSE (Rule 21). Two faults measured 2026-10-13:
  # state beside the home (~/Documents/Ymir/state) and state INSIDE the public repo
  # (ymir/.agents/state, ymir/bin/state — git-ignored, so no guard could see it either).
  [ -d "$YMIR_HOME/state" ] || return 1
  local baddir
  for baddir in "$HOME/Documents/Ymir" "$HOME/hodd"; do  # allow-home-default: names the LEGACY drift paths on purpose (Rule 21)
    [ -e "$baddir" ] && return 1
  done
  if [ -n "${ROOT:-}" ]; then
    for baddir in "$ROOT/.agents/state" "$ROOT/bin/state"; do
      # An EMPTY leftover holds no state (the 0008 migration rmdirs what it emptied); only a
      # directory with something in it is state in the repo. f_hoard removes the empty one.
      [ -e "$baddir" ] || continue
      [ -d "$baddir" ] && [ -z "$(ls -A "$baddir" 2>/dev/null)" ] && continue
      return 1
    done
  fi
  # A COMPANY OR PROJECT DOCUMENT MUST NOT SIT IN THE OPERATOR'S OWN SHELF (Rule 21):
  # The RECORD's old `hodd/life` is the operator's own, never a company's or a project's.
  # (plan 331: a REAL old shelf is already refusal 2 above; the one-cycle link to `life/` is the
  # operator's own life/, where work/ belongs — so this older scan runs only on a real directory.)
  local life="$h/life"   # retired-path-ok: this is the DETECTOR for a home not yet migrated (plan 331.3)
  if [ -d "$life" ] && [ ! -L "$life" ]; then
    [ -d "$life/work" ] && return 1
    local cid
    for cid in "$YMIR_HOME"/hodd/identity/companies/*/; do
      [ -d "$cid" ] || continue
      cid="$(basename "$cid")"
      [ "$cid" = '*' ] && continue
      find "$life" -maxdepth 3 -iname "*$cid*" -print -quit 2>/dev/null | grep -q . && return 1
    done
  fi
  for k in identity data docs secrets tenants; do
    [ -d "$YMIR_HOME/$k" ] && return 1
  done
  # A session-lock pointer that names another machine's home is stale drift: the
  # lock is machine-local, but the pointer lives in the synced home, so a box
  # reinstalled under a new username inherits the old one. The arm then tries to
  # mkdir a foreign home and fails with EACCES, stranding supervision (2026-09-23).
  local lp="$YMIR_HOME/state/.lock-path" rec
  if [ -f "$lp" ]; then
    rec="$(head -n1 "$lp" 2>/dev/null | tr -d '[:space:]')"
    if [ -n "$rec" ] && [ -n "${HOME:-}" ] && [ "$rec" != "$HOME" ] && [ "${rec#"$HOME"/}" = "$rec" ]; then
      return 1
    fi
  fi
  return 0
}
f_hoard() {
  local h; h="$(_hoard_root)"
  mkdir -p "$h" 2>/dev/null || return 1
  # Runtime artefacts and the retired identity-save shelf are moved out of the record to the
  # state shelf, never deleted (plan 442, P-0152, P-0197).
  local f rel dest
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    rel="${f#"$h"/}"; dest="$YMIR_HOME/state/retired-runtime/$rel"
    mkdir -p "${dest%/*}" 2>/dev/null && mv -f "$f" "$dest" 2>/dev/null || true
  done < <(find "$h" \( -path "$h/secrets" -o -path "$h/state" -o -path "$h/life" -o -name .git \) -prune -o -type f \
             \( -name '*.pid' -o -name '*.sock' -o -name '*.lock' -o -name '*.lease' -o -name '*.woke' -o -name '*.launch.sh' \
                -o -name '*.status' -o -name '.status' \) -print 2>/dev/null)
  if [ -d "$h/saves/assistant" ] && [ -n "$(ls -A "$h/saves/assistant" 2>/dev/null)" ]; then
    dest="$YMIR_HOME/state/retired/saves-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$YMIR_HOME/state/retired" 2>/dev/null && mv "$h/saves/assistant" "$dest" 2>/dev/null || true
    if [ -d "$YMIR_HOME/.git" ]; then
      git -C "$YMIR_HOME" add -u -- hodd/saves/assistant >/dev/null 2>&1 || true
      YMIR_ALLOW_DELETE="retired identity saves archived to state/retired" \
        git -C "$YMIR_HOME" commit -q -m "hoard: retired identity saves archived in state/" \
          -m "Home-Backup: eir" -- hodd/saves/assistant >/dev/null 2>&1 || true
    fi
  fi
  # A flat duplicate beside hodd/ is the drift: merge it in, never clobber.
  local k
  for k in identity data docs secrets tenants; do
    local src="$YMIR_HOME/$k"
    [ -d "$src" ] || continue
    mkdir -p "$h/$k" 2>/dev/null || continue
    cp -an "$src/." "$h/$k/" 2>/dev/null || true
    rm -rf "$src" 2>/dev/null || true
  done
    # A layout entry naming a nonexistent dir is repointed at the hoard.
    local lay="$YMIR_HOME/.ymir-layout.yaml" k2 p rp maproot
    if [ -f "$lay" ] && [ -d "$h" ]; then
      maproot="$(sed -nE 's/^git_repo: "([^"]+)".*/\1/p' "$lay" 2>/dev/null | head -1)"
      for k2 in identity data secrets docs tenants; do
        p="$(sed -nE "s/^  $k2: \"([^\"]+)\".*/\1/p" "$lay" | head -1)"
        [ -n "$p" ] || continue
        rp="$p"
        if [ ! -d "$rp" ] && [ -n "$maproot" ] && [ "${p#"$maproot"}" != "$p" ]; then
          rp="$YMIR_HOME/${p#"$maproot"/}"
        fi
        # Resolves under this root, or under a container's view of the same home:
        # nothing to repoint.
        if [ -d "$rp" ]; then continue; fi
        if [ "${p#/}" = "$p" ] && [ -d "$YMIR_HOME/$p" ]; then continue; fi
        sed -i "s|^  $k2: .*|  $k2: \"$h/$k2\"|" "$lay"
      done
    fi
  # An empty state directory inside the repo tree is a leftover shell, never state: remove it.
  local sd
  for sd in "$ROOT/.agents/state" "$ROOT/bin/state"; do
    [ -d "$sd" ] && rmdir "$sd" 2>/dev/null || true
  done
  # A stale session-lock pointer (see s_hoard) is repointed at this machine.
  local lp="$YMIR_HOME/state/.lock-path" rec want
  if [ -f "$lp" ]; then
    rec="$(head -n1 "$lp" 2>/dev/null | tr -d '[:space:]')"
    if [ -n "$rec" ] && [ -n "${HOME:-}" ] && [ "$rec" != "$HOME" ] && [ "${rec#"$HOME"/}" = "$rec" ]; then
      want="${BROKK_MACHINE_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir}/brokk.lock"
      printf '%s\n' "$want" >"$lp" 2>/dev/null || true
    fi
  fi
  s_hoard
}

# Each branch PRINTS the command that produces the fact; the caller evaluates it
# (the branches used to be bare command text, which is a command-not-found — a
# single quoted word, not a command — so every row's detail came out EMPTY, and
# the `arm` surface is the one the plan's proof asks to NAME the arm, 2026-09-27).
detail() { # <name> -> the command that prints one short fact
  case "$1" in
    tea)       printf '%s\n' "tea --version 2>/dev/null | head -1" ;;
    floors)    printf '%s\n' "[ -x $SCRIPT_DIR/../engine/prereq-ensure.sh ] && echo 'tool floors'" ;;
    herdr)     printf '%s\n' "have herdr && herdr --version 2>/dev/null | head -1 || { have tmux && tmux -V | sed 's/^/tmux fallback: /' || echo 'no pane backend'; }" ;;
    a2abridge) printf '%s\n' a2abridge_detail ;;
    agentroad) printf '%s\n' agentroad_detail ;;
    powercap)  printf '%s\n' "powercap_detail | grep . || echo 'the CPU power limit matches the home (or nothing is asked of this machine)'" ;;
    unitdrift) printf '%s\n' "unitdrift_detail | grep . || echo 'every installed unit runs what its source says'" ;;
    voice)     printf '%s\n' "door_reason $SCRIPT_DIR/../voice/voice-ensure.sh status" ;;
    hnoss)     printf '%s\n' "door_reason $SCRIPT_DIR/../pi/hnoss-ensure.sh status" ;;
    snotra)    printf '%s\n' "door_reason $SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh status" ;;
    council)   printf '%s\n' "door_reason $SCRIPT_DIR/../pi/logretta-ensure.sh status" ;;
    vault)     printf '%s\n' "door_reason $SCRIPT_DIR/../vault/hnitbjorg-ensure.sh status" ;;
    vaultkeys) printf '%s\n' "$SCRIPT_DIR/../vault/vault-relock.sh --check 2>&1 | grep -E '\"(opens|identity|declared|undeclared|plain-text tracked|legacy key tracked)\"' | sed -E 's/^ *\"([^\"]*)\",\"([^\"]*)\".*/\\1: \\2/' | paste -sd';' - | cut -c1-240" ;;
    secrets-perms) printf '%s\n' secrets_perms_detail ;;
    containers) printf '%s\n' "containers_broken | head -3 | paste -sd';' - | grep . || echo 'no unhealthy or DNS-broken container'" ;;
    projects)  printf '%s\n' "$SCRIPT_DIR/../records/project.sh --audit --quiet; $SCRIPT_DIR/../records/project.sh --github 2>/dev/null | grep '^  - ' | head -3 | tr -d '\"' | paste -sd';' -" ;;
    ward)      printf '%s\n' "door_reason $SCRIPT_DIR/../ward/security-audit.sh check" ;;
    hermes)    printf '%s\n' "have hermes && echo present || echo absent" ;;
    sessrumnir)printf '%s\n' "[ -d $APP_SESSRUMNIR/out ] && echo built || echo 'not built'" ;;
    apps)      printf '%s\n' "{ $ROOT/bin/apps/apps.sh apparmor --check 2>&1 | grep -v '\"skip\"'; $ROOT/bin/apps/apps.sh walls 2>&1 | grep -vE '\"walled\"'; $ROOT/bin/apps/apps.sh preflight --all 2>&1 | grep -vE '\"(ok|skip)\"'; $ROOT/bin/apps/apps.sh check 2>&1 | grep -vE '\"(green|legacy|archived|skip)\"'; } | grep -vE '^[a-z0-9-]+\\[' | tr -d '\"' | paste -sd ';' - | cut -c1-300" ;;
    bilskirnir)printf '%s\n' "h=\"\$(. $ROOT/bin/desktop/app-lib.sh; app_dir bilskirnir d; printf %s \"\$d\")\"; [ -x \"\$h/setup.sh\" ] && { \"\$h/setup.sh\" --check 2>&1 | tail -1; } || echo 'not on this machine (bin/apps/apps.sh install bilskirnir)'" ;;
    well)      printf '%s\n' well_detail ;;
    memory)    printf '%s\n' memory_detail ;;
    mail)      printf '%s\n' mail_detail ;;
    models)    printf '%s\n' models_detail ;;
    mcp)       printf '%s\n' "echo 'a2abridge + the well door'" ;;
    browser)   printf '%s\n' browser_detail ;;
    huginn)    printf '%s\n' huginn_detail ;;
    graphics)  printf '%s\n' "if [ -z \"\${DISPLAY:-}\${WAYLAND_DISPLAY:-}\" ]; then echo headless; else echo \"\$(graphics_block 2>/dev/null | sed -n '1p' | sed 's/.*{//;s/}//') · \$(graphics_policy 2>/dev/null)\"; fi" ;;
    harness)   printf '%s\n' "s_harness && echo 'deployed extensions resolve their bin/' || echo 'no live root recorded'" ;;
    pidoor) printf '%s\n' pidoor_detail ;;
    pirun) printf '%s\n' pirun_detail ;;
    claudehooks) printf '%s\n' claudehooks_detail ;;
    renewal)   printf '%s\n' renewal_detail ;;
    housewatch)printf '%s\n' housewatch_detail ;;
    nornir)    printf '%s\n' nornir_detail ;;
    headset)   printf '%s\n' "$SCRIPT_DIR/../voice/headset.sh check 2>&1 | head -2 | paste -sd';' -" ;;
    opencode)  printf '%s\n' "command -v opencode >/dev/null 2>&1 && $SCRIPT_DIR/../seat/opencode-launcher.sh check 2>&1 | sed -n '2p' | sed -E 's/^ *\"[a-z]+\",//; s/\"//g' || echo 'no opencode on this host'" ;;
    arm)       printf '%s\n' "$SCRIPT_DIR/../pi/syn-watch.sh status --detail 2>/dev/null | head -1 || echo 'arm door missing'" ;;
    armpin)    printf '%s\n' "$SCRIPT_DIR/../seat/armpin.sh --detail 2>/dev/null | head -1 || echo 'armpin door missing'" ;;
    runtimepin) printf '%s\n' runtimepin_detail ;;
    roddhelm)  printf '%s\n' "$SCRIPT_DIR/../voice/rodd-helm.sh --check 2>&1 | head -1 || echo 'rodd-helm door missing'" ;;
    gates)     printf '%s\n' gates_detail ;;
    gatepack)  printf '%s\n' gatepack_detail ;;
    lock)      printf '%s\n' "cat $STATE/.lock 2>/dev/null | tr -d '[:space:]' | sed 's/^/pid /' || echo none" ;;
    migrations)printf '%s\n' "echo 'structure'" ;;
    shells)    printf '%s\n' 'shell_surfaces | while IFS= read -r s; do d=""; app_dir "$s" d 2>/dev/null || d=""; [ -n "$d" ] && printf "%s %s; " "$s" "$(electron_runtime_state "$d" "$ROOT" "$(app_pkg "$s")" 2>/dev/null)"; done' ;;
    hoard)     printf '%s\n' "_hr=\"\$(hoard_refusals)\"; if [ -n \"\$_hr\" ]; then printf '%s\n' \"\$_hr\" | head -3 | paste -sd';' -; else printf 'hoard %s' \"\$(_hoard_root)\" ; [ -d \"\$YMIR_HOME/identity\" ] && printf ' +flat-duplicate' ; printf ' · four shelves hold their own kind\n'; fi" ;;
    autoboot)  printf '%s\n' "$SCRIPT_DIR/../engine/ymir-autoboot.sh verify >/dev/null 2>&1 && echo 'boot proven' || echo 'boot gap — bin/engine/ymir-autoboot.sh verify'" ;;
    seatpaths) printf '%s\n' "printf '%s' \"$(seat_profile)\" ; grep -qF \"$HOME/.bun/bin\" \"$(seat_profile)\" 2>/dev/null && printf ' carries the marked block' || printf ' does not carry ~/.bun/bin — a unit or validator will not find bun'" ;;
    hooks)     printf '%s\n' "printf 'installed hooks' ; _hk=\"$(cd "$ROOT" && git rev-parse --git-path hooks 2>/dev/null || printf '.git/hooks')\"; case \"\$_hk\" in /*) ;; *) _hk=\"$ROOT/\$_hk\" ;; esac; [ -x \"\$_hk/pre-commit\" ] && printf ' present' || printf ' MISSING — a guarded deletion and a staged secret would both pass'" ;;
    seats)     printf '%s\n' seats_detail ;;
    seatreap)  printf '%s\n' "printf 'a finished-idle seat kept past a day' ; for f in $STATE/.*.idle-since $ROOT/state/.*.idle-since; do [ -f \$f ] && echo \$(basename \$f); done" ;;
    packaging) printf '%s\n' "bash \"$SCRIPT_DIR/../gates/guards/packaging-guard.sh\" --repo \"$ROOT\" check 2>&1 | grep -o 'the File directive names a file that does not exist: [^)]*' | head -1 || printf 'every named input exists'" ;;
  esac
}

# A healthy row whose detail would be a door's first complaint says plainly that it is healthy instead.
ok_text() {
  case "$1" in
    voice)   printf 'the voice engines and the face answer' ;;
    hnoss)   printf 'the design door is seated' ;;
    housewatch) printf 'housewatch timer is enabled and active' ;;
    snotra)  printf 'the meeting ear has an engine' ;;
    council) printf 'the council roster stands' ;;
    vault)   printf 'the vault tooling stands (a sealed vault is healthy)' ;;
    vaultkeys) printf "the vault opens with this seat's SSH key, and the declarations match GitHub" ;;
    secrets-perms) printf 'every config file that carries a key-shaped value is mode 600' ;;
    ward)    printf 'no door above the floor' ;;
    # the slow surfaces: a healthy row needs no second reading to say what its detail would have said
    # (measured 2026-12-13 under load: agentroad 156 s + 155 s, claudehooks 168 s + 126 s)
    agentroad)   printf 'backend door answers · relay seated · no bridge name lies' ;;
    claudehooks) command -v claude >/dev/null 2>&1 && printf 'the Claude hooks: AGENTS.md · Eindri-only · NDA-write (the global Gná arm is opt-in)' || printf 'no claude on this host' ;;
    nornir)      printf 'every job is where it should be' ;;
    runtimepin)  printf 'every unit and launcher is on the pin%s' "$(runtimepin_candidate)" ;;
  esac
}

broken=0
unconfigured=0
OWED=""   # surface<TAB>risk, one per line: broken, and not mended by this run
CONTRACT_ROWS=""   # surface<TAB>risk<TAB>mend_ready<TAB>owed_since<TAB>action (plan 444)
MENDED=""; FAILED=""   # for the ledger (plan 356): what this run mended and what it could not
_eir_now() { if [ -n "${EIR_NOW:-}" ]; then printf '%s\n' "$EIR_NOW"; else date -u '+%Y-%m-%dT%H:%M:%SZ'; fi; }
MACHINE="${YMIR_EIR_MACHINE:-${YMIR_HOST:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}}"
if [ "$ACTION" = "fix" ]; then
  for s in "${SURFACES[@]}"; do
    if [ -n "$FIX_ONLY" ]; then case " $FIX_ONLY " in *" $s "*) ;; *) continue ;; esac; fi
    surface_skip "$s" && continue
    declare -F "s_$s" >/dev/null || continue
    "s_$s" >/dev/null 2>&1 && continue
    risk="$(surface_risk "$s")"
    # --safe (Gróa's road, plan 278): only a `safe` mend runs unattended. A named surface is the operator
    # asking for that one, so it is mended whatever its class — except `never`, which no door can mend.
    if [ "$risk" = never ] || { [ "$FIX_SAFE" = 1 ] && [ "$risk" != safe ]; } || surface_unmendable "$s"; then
      _shown="$risk"; surface_unmendable "$s" && _shown=never
      printf 'eir: owed %s (%s) — bin/agents/eir-doctor.sh fix %s\n' "$s" "$_shown" "$s"
      continue
    fi
    # A package need (`needs: npm:…`) is never installed by the safe mend (plan 444): the installer door
    # does it when asked by name, and the safe road names it and leaves the surface owed.
    if needs_missing "$s"; then
      if [ "$FIX_SAFE" = 1 ]; then
        printf 'eir: owed %s (needs %s) — %s\n' "$s" "$(surface_needs "$s")" "$(needs_installer "$s")"
        continue
      fi
      if ! eval "$(needs_installer "$s")" >/dev/null 2>&1; then
        printf 'eir: could not mend %s (needs %s) — %s\n' "$s" "$(surface_needs "$s")" "$(needs_installer "$s")" >&2
        FAILED="$FAILED $s"
        continue
      fi
    fi
    if declare -F "f_$s" >/dev/null && "f_$s" >/dev/null 2>&1 && "s_$s" >/dev/null 2>&1; then
      printf 'eir: mended %s\n' "$s"
      MENDED="$MENDED $s"
      # Every mend is a Runes entry (operational law 3); the line carries the surface and the class.
      [ "${YMIR_EIR_TEST:-}" = 1 ] || { [ -x "$SCRIPT_DIR/../records/runes-append.sh" ] && \
        "$SCRIPT_DIR/../records/runes-append.sh" eir mend --message "eir mended surface $s (risk $risk)" >/dev/null 2>&1; } || true
    else
      FAILED="$FAILED $s"
      printf 'eir: could not mend %s (%s) — bin/agents/eir-doctor.sh fix %s, then read its row\n' "$s" "$risk" "$s" >&2
    fi
  done
fi

rows=""
count=0
for s in "${SURFACES[@]}"; do
  if surface_skip "$s"; then
    state=skip
    d="$(surface_detail_skip "$s")"
    rows="${rows}  \"${s}\",\"${state}\",\"${d}\"\n"
    count=$((count+1))
    continue
  fi
  # A surface may NAME its own state where a yes/no would be a lie (the mail desk:
  # answering with no account is not healthy, and it is not broken either).
  named=""
  case "$s" in mail) named="$(mail_state)" ;; esac
  if [ -n "$named" ]; then
    state="$named"
    case "$state" in
      # `mail` speaks three words, and one of them is `ok`. The catch-all below counted a HEALTHY
      # desk as broken — measured 2026-11-10: every surface said ok, and the header said "broken 1".
      ok)           : ;;
      unconfigured) unconfigured=$((unconfigured+1)) ;;
      *)            broken=$((broken+1)) ;;
    esac
  elif ! declare -F "s_$s" >/dev/null; then state=broken; broken=$((broken+1)); d_override="the register names this surface but Eir has no check for it (s_$s)"
  elif "s_$s" >/dev/null 2>&1; then state=ok
  elif surface_ok "$s"; then state=ok; d_override="tmux fallback"
  else state=broken; broken=$((broken+1)); fi
  if [ "$state" = ok ] && [ -n "$(ok_text "$s")" ]; then d="$(ok_text "$s")"
  else d="$(eval "$("detail" "$s" 2>/dev/null)" 2>/dev/null | head -1)"; fi
  [ -n "${d_override:-}" ] && { d="$d_override"; d_override=""; }
  # A broken row ALWAYS carries a reason and the command (plan 278, problem 10): `voice` and `hnoss`
  # printed an empty detail, which told the operator nothing.
  _marker="$LEDGER_STATE/eir/owed-since/$s"
  if [ "$state" = broken ]; then
    [ -n "$d" ] || d="the check gave no reason — bin/agents/eir-doctor.sh fix $s"
    d="$(printf '%s' "$d" | tr -d '"')"
    _orisk="$(surface_risk "$s")"; surface_unmendable "$s" && _orisk=never
    OWED="${OWED}${s}	${_orisk}
"
    if [ ! -f "$_marker" ]; then mkdir -p "$(dirname "$_marker")" 2>/dev/null; _eir_now >"$_marker" 2>/dev/null || true; fi
    _risk="$(surface_risk "$s")"
    _mr=0
    if [ "$_risk" = safe ] && declare -F "f_$s" >/dev/null && ! needs_missing "$s"; then _mr=1; fi
    if needs_missing "$s"; then _action="$(needs_installer "$s")"
    elif [ "$_risk" = ask ]; then _action="bin/agents/eir-doctor.sh fix $s"
    elif [ "$_risk" = never ]; then _action="report only — read its row in bin/agents/eir-doctor.sh check"
    else _action="bin/agents/eir-doctor.sh fix $s"; fi
    _since="$(cat "$_marker" 2>/dev/null || true)"
    CONTRACT_ROWS="${CONTRACT_ROWS}${s}	${_risk}	${_mr}	${_since}	${_action}
"
  else
    rm -f "$_marker" 2>/dev/null || true
  fi
  rows="${rows}  \"${s}\",\"${state}\",\"${d}\"\n"
  count=$((count+1))
done

# THE LEDGER (plan 356, Part 3): every surface of every run, appended in the home; a surface that breaks on a second
# day in a week goes to the arm holder once. A test run writes it only when it asks (YMIR_EIR_LEDGER=1).
if [ -n "${YMIR_HOME:-}" ] && { [ "${YMIR_EIR_TEST:-}" != 1 ] || [ "${YMIR_EIR_LEDGER:-}" = 1 ]; }; then
  repeats="$(printf '%b' "$rows" | python3 "$SCRIPT_DIR/eir_ledger.py" record --mended "$MENDED" --failed "$FAILED" 2>/dev/null || true)"
  if [ -n "$repeats" ]; then
    printf '%s\n' "$repeats" >&2
    [ "${YMIR_EIR_TEST:-}" = 1 ] || while IFS= read -r line; do
      bash "$SCRIPT_DIR/../voice/rodd-arm.sh" tell --from "script eir" "$line" >/dev/null 2>&1 || true
    done <<<"$repeats"
  fi
fi

printf 'eir[1]{action,root,broken}:\n  "%s","%s",%s\n' "$ACTION" "$ROOT" "$broken"
printf 'health[%d]{surface,state,detail}:\n' "$count"
printf '%b' "$rows"
# For the eye, on stderr: marks and colour; for the pipe, the TOON above.
if [ -t 2 ]; then
  printf '\n' >&2
  while IFS='|' read -r surface state detail; do
    [ -n "$surface" ] || continue
    style_line "$state" "$surface" "$detail"
  done <<<"$(printf '%b' "$rows" | sed 's/^  //; s/"//g; s/,/|/; s/,/|/')"
fi
if [ "$broken" != 0 ] || [ "$unconfigured" != 0 ]; then
  # One line per broken surface with its risk class, so Gróa and the operator read the same owed list
  # (plan 278). Machine-clean: `owed: <surface> <risk>`.
  printf '%s' "$OWED" | while IFS=$'\t' read -r _s _r; do [ -n "$_s" ] && printf 'owed: %s %s\n' "$_s" "$_r"; done
  [ "$broken" != 0 ] && printf 'eir: %s surface(s) need mending — run: bin/agents/eir-doctor.sh fix\n' "$broken"
  [ "$unconfigured" != 0 ] && printf 'eir: %s surface(s) are unconfigured — a name must be DECLARED, never mended\n' "$unconfigured"
  # A scheduled `fix --safe` fails only when a mend it was allowed to try failed.
  # The surfaces left broken because they are owed to the operator (ask/never, or
  # safe-blocked like runtimepin) are reported above and do not make the row FAIL.
  if [ "$ACTION" = fix ] && [ "$unconfigured" = 0 ] && [ -z "$(printf '%s' "$FAILED" | tr -d ' ')" ]; then
    exit 0
  fi
fi
contract_failed=0
if [ "$CONTRACT" = 1 ]; then
  _cf="$(mktemp 2>/dev/null || printf '%s' "${TMPDIR:-/tmp}/eir-contract.$$")"
  printf '%b' "$CONTRACT_ROWS" >"$_cf"
  DECISION_STATE="$LEDGER_STATE" YMIR_STATE_DIR="$LEDGER_STATE" YMIR_HOME="${YMIR_HOME:-}" YMIR_EIR_MACHINE="$MACHINE" \
    python3 "$SCRIPT_DIR/eir_contract.py" --owed-file "$_cf" --home "${YMIR_HOME:-}" --state "$LEDGER_STATE" --machine "$MACHINE" --open-ask || contract_failed=1
  rm -f "$_cf" 2>/dev/null || true
fi
if [ "$broken" != 0 ] || [ "$unconfigured" != 0 ] || [ "$contract_failed" != 0 ]; then
  exit 1
fi
exit 0
