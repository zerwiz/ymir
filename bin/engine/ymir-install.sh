#!/usr/bin/env bash
# ymir-install.sh — THE FIRST SETUP. Stand the full Ymir up for the operator:
# prerequisites, the single-tenant workspace tree, the OSS engines (treehouse /
# sandcastle / no-mistakes), the sandbox image, the well (engram) + harness MCP,
# the loaders, the registries, and the runtime services. Idempotent. Galdr TOON.
#
# Usage:
#   bin/engine/ymir-install.sh [--check] [--role heart|forge|dev|hand] [--skip-engines] [--skip-services] [--no-desktop] [--yes]
#   bin/engine/ymir-install.sh --plan [--json]     # the plan, computed — changes nothing
#   bin/engine/ymir-install.sh --yes | --non-interactive | --accept-all-defaults
#   bin/engine/ymir-install.sh --status
#   bin/engine/ymir-install.sh --version
#
# The consent a real install asks for is not a recited paragraph: it is the PLAN
# printed by bin/bridge/ymir-plan.sh — probed on THIS host, one row per step, each with
# its state and the reason for it. A paragraph drifts behind the code; a plan is
# computed from it every run.
#
# Exit: 0 all good (or --check/--plan), 1 a step failed, 2 usage, 3 declined.
set -u

# --- portability shim: bin/fleet/ymir-platform.sh --------------------------------
if [ -z "${YMIR_PLATFORM_LOADED:-}" ]; then
  _ymir_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  for _ymir_c in "${_ymir_dir}/../fleet/ymir-platform.sh" "$(CDPATH='' cd "$_ymir_dir" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)/bin/fleet/ymir-platform.sh"; do
    [ -r "$_ymir_c" ] && { . "$_ymir_c"; YMIR_PLATFORM_LOADED=1; break; }
  done
  unset _ymir_dir _ymir_c
fi

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"

# The operator's settings and secrets live in the home they chose, never in the
# code tree — a packaged install replaces its tree on upgrade, and a credential
# must never sit in a tree that ships (Rule 04).
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  _yr="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _yc in "$_yr/hoard-lib.sh" "$_yr/../vault/hoard-lib.sh" "$_yr/../../vault/hoard-lib.sh"; do
    [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yr _yc
fi
hoard_settings_dir YMIR_SETTINGS_DIR
hoard_local_env YMIR_ENV_FILE
# The home is the OPERATOR's to choose, never ours to assume. Resolution:
# $YMIR_HOME (explicit) → the choice recorded at a previous installation →
# the one documented default. An interactive run ASKS and RECORDS the answer
# (step_home); --check never writes, --yes takes what is recorded.
# The hoard resolves through the shared lib, so the installer can never disagree
# with bin/vault/hodd.sh about where private data lives — and never points inside the
# repo (Rule 04).
# shellcheck source=bin/vault/hoard-lib.sh
. "$SCRIPT_DIR/../vault/hoard-lib.sh"
# The role lib — what this machine IS, and the components its roles owe (plan 51
# P1). It resolves the home through hoard-lib, so it loads right after it.
if [ -z "${YMIR_ROLE_LIB_LOADED:-}" ] && [ -r "$SCRIPT_DIR/../fleet/role-lib.sh" ]; then
  . "$SCRIPT_DIR/../fleet/role-lib.sh"; YMIR_ROLE_LIB_LOADED=1
fi
# shellcheck source=bin/desktop/app-lib.sh
. "$SCRIPT_DIR/../desktop/app-lib.sh"
# The runtime resolver answers for every desktop surface (P1, 2026-09-24); load
# it beside app-lib so the install steps and the verifier speak its language.
if [ -z "${YMIR_ELECTRON_LIB_LOADED:-}" ] && [ -r "$SCRIPT_DIR/../desktop/electron-lib.sh" ]; then
  . "$SCRIPT_DIR/../desktop/electron-lib.sh"; YMIR_ELECTRON_LIB_LOADED=1
fi
ymir_home_root YMIR_HOME
# Where the smithy's parts live: apps/smidja-factory in a clone, or the
# @zerwiz/smidja-factory package in an npm install (bin/desktop/smidja-lib.sh).
if [ -z "${YMIR_SMIDJA_LIB_LOADED:-}" ]; then
  _ys="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for _yc in "$_ys/smidja-lib.sh" "$(CDPATH='' cd "$_ys" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)/bin/desktop/smidja-lib.sh"; do
    [ -r "$_yc" ] && { . "$_yc"; YMIR_SMIDJA_LIB_LOADED=1; break; }
  done
  unset _ys _yc
fi
smidja_visualizer_dir SMIDJA_VIZ
smidja_factory_dir SMIDJA_FACTORY

# The operator's own shelf (plan 331): life/ at the home root — never a workspaces/ beside it.
WORKSPACE="${YMIR_WORKSPACE:-$YMIR_HOME/life}"
hoard_root HOARD
DOMAINS="company marketing development life me"

CHECK=0; SKIP_ENGINES=0; SKIP_SERVICES=0; ASSUME_YES=0; NO_DESKTOP=0; PLAN_ONLY=0; PLAN_ARGS=(); ROLE_FLAG=""
case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;; -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK=1; shift ;;
    --plan|--dry-run) PLAN_ONLY=1; shift ;;
    --json|--blocked) PLAN_ARGS+=("$1"); shift ;;
    --phase) PLAN_ARGS+=("$1" "${2-}"); shift 2 ;;   # --phase carries its number
    --role) ROLE_FLAG="${2-}"; shift 2 ;;
    --role=*) ROLE_FLAG="${1#--role=}"; shift ;;
    --skip-engines) SKIP_ENGINES=1; shift ;;
    --skip-services) SKIP_SERVICES=1; shift ;;
    --no-desktop) NO_DESKTOP=1; shift ;;
    --yes|-y|--non-interactive|--accept-all-defaults) ASSUME_YES=1; shift ;;
    --status) exec "$SCRIPT_DIR/ymir-install.sh" --check ;;
    *) printf 'error: unknown flag %s\nhelp: bin/engine/ymir-install.sh [--check|--plan|--role heart|forge|dev|hand|--skip-engines|--skip-services|--no-desktop|--yes]\n' "$1" >&2; exit 2 ;;
  esac
done

# A role named on the command line is the strongest statement of what this
# machine IS. An unknown name is REFUSED here, before anything changes — never
# mapped to a guessed set. (The resolved role is exported so every child —
# bin/fleet/role.sh, bin/fleet/topology.sh, the plan — reads the same fact.)
if [ -n "$ROLE_FLAG" ]; then
  for _r in ${ROLE_FLAG//,/ }; do
    case " heart forge dev hand " in *" $_r "*) ;; *)
      printf 'error: unknown role %s\nhelp: --role heart|forge|dev|hand (a comma list names a machine with two roles)\n' "$_r" >&2; exit 2 ;;
    esac
  done
  export YMIR_ROLE="$ROLE_FLAG"
fi
unset _r

# The plan is a question, not a change: it prints and exits without writing.
if [ "$PLAN_ONLY" = 1 ]; then
  exec "$SCRIPT_DIR/../bridge/ymir-plan.sh" ${PLAN_ARGS[@]+"${PLAN_ARGS[@]}"}
fi

# The cloth (bin/desktop/ymir-style.sh): colour, marks and spacing for the human, while
# every row of data stays TOON on stdout.
. "$SCRIPT_DIR/../desktop/ymir-style.sh"
style_init

declare -a IDS STATUS DETAIL
# The code minted for this install, reported at the end so it is not lost in the
# step table. Empty on --check, and when no code could be minted.
add() { IDS+=("$1"); STATUS+=("$2"); DETAIL+=("$3"); }
have() { command -v "$1" >/dev/null 2>&1; }
TOON="install[0]{step,status,detail}:"

# The step chain below is gated on exactly this; nothing else selects components.
# The resolution chain, the component table, and the machine-card writer live in
# bin/fleet/role-lib.sh (functions only), so a test drives them without an install.
ROLE_SET=""; ROLE_SRC="none"; ROLE_HOST=""; ROLE_COMPONENTS="core"; ROLE_DEFAULTED=0

role_gate() {  # <id> <role|r,r> <what> — a step runs only when this machine holds one
  local id="$1" need="$2" what="$3" r
  [ -n "$ROLE_SET" ] || { add "$id" SKIP "no role declared — pass --role <r> or bin/fleet/role.sh set <host> heart|forge|dev|hand"; return 1; }
  for r in ${need//,/ }; do role_has "$r" && return 0; done
  add "$id" SKIP "not this machine's role ($need only) — $what"
  return 1
}

# ── consent ──────────────────────────────────────────────────────────────
# Show exactly what will change and require explicit acceptance. A real
# install touches the machine (packages, a docker image, raised services),
# so it never proceeds on silence. The plan is COMPUTED here (bin/bridge/ymir-plan.sh
# probes this host) — never a paragraph that can drift behind the code.
confirm_install() {
  [ "$ASSUME_YES" = 1 ] && return 0
  if [ ! -t 0 ]; then
    printf 'error: refusing a non-interactive install without --yes\nhelp: re-run with --yes to accept non-interactively, or --plan / --check to preview\n' >&2
    exit 3
  fi
  style_title "Ymir first setup" "the plan below is probed on this machine, not recited"
  cat <<'PLAN'
Each row is a phase, a step, its state, and why.

  DO        a change will be made
  SKIP      already satisfied — nothing to do
  INFO      a fact about this host; no change implied
  BLOCKED   cannot run — the reason names what is missing
  CONSENT   needs your word (a credential, an invite, the desktop shells)

Nothing is deleted. Every step is idempotent.
PLAN
  printf '\n'
  # The rendering lives on stderr (the cloth); the TOON on stdout is data and is
  # dropped here. Sending BOTH to /dev/null is how the plan became invisible.
  bash "$SCRIPT_DIR/../bridge/ymir-plan.sh" --colour >/dev/null || true
  printf '\nProceed with the install? [y/N] '
  read -r reply || reply=""
  case "$reply" in
    y|Y|yes|YES)
      # Consent must not be followed by silence: the install is minutes of work, so say
      # how much follows and let each step name itself as it runs.
      printf '\n  proceeding — %s steps. Each names itself as it runs, with its time.\n\n' "${STEP_TOTAL:-29}"
      ;;
    *) printf 'install declined — nothing was changed.\n'; exit 3 ;;
  esac
}

# ── 0c. the pinned runtime (plan 269) ─────────────────────────────────────────
# Every Ymir service and app runs from ~/ymir-runtime, a checkout that only ever stands on main, from the
# FIRST install (RULES/02 §7, RULES/51). Before this step existed the pin was seated by hand, so a fresh
# machine ran every service from its working tree — and the pre-push ward `runtime-pinned` refused the
# first push. The step seats the pin, records it in <home>/config/runtime.env, and has the one writer
# (bin/engine/units.sh, register config/units.yaml) put every unit and launcher on it. Idempotent.
step_runtime() {
  local door="$SCRIPT_DIR/runtime-seat.sh" out rc
  [ -x "$door" ] || { add runtime SKIP "no bin/engine/runtime-seat.sh in this tree"; return; }
  have git || { add runtime FAIL "git is required to seat the pinned runtime"; return; }
  if [ "$CHECK" = 1 ]; then
    if out="$("$door" --check 2>&1)"; then add runtime OK "the pinned runtime stands and every unit and launcher is on it"
    else add runtime WARN "$(printf '%s' "$out" | tail -1 | cut -f1,3 | tr '\t' ' ') — a full run seats it"; fi
    return
  fi
  out="$("$door" 2>&1)"; rc=$?
  if [ "$rc" = 0 ]; then
    add runtime OK "$(printf '%s' "$out" | tail -1 | cut -f2-3 | tr '\t' ' ')"
  else
    add runtime FAIL "$(printf '%s' "$out" | grep -m1 '^FAIL' | cut -f2-3 | tr '\t' ' ') — bin/engine/runtime-seat.sh shows it"
  fi
}

# The macOS service layer (plan 293, RULES/05): a Mac has no systemd, so `systemctl --user` is answered by
# launchd through bin/engine/launchd-user.py. Seated right after the pin, so every later step that writes
# or raises a unit finds it. Off a Mac this is a clean skip.
step_launchd() {
  local door="$SCRIPT_DIR/launchd-ensure.sh" out
  case "$(uname -s 2>/dev/null)" in Darwin*) ;; *) add launchd SKIP "not a Mac — systemd runs the units here"; return ;; esac
  [ -x "$door" ] || { add launchd SKIP "no bin/engine/launchd-ensure.sh in this tree"; return; }
  if [ "$CHECK" = 1 ]; then
    if "$door" check >/dev/null 2>&1; then add launchd OK "systemctl --user is answered by launchd"
    else add launchd WARN "the launchd layer is not seated — a full run seats it (bin/engine/launchd-ensure.sh ensure)"; fi
    return
  fi
  out="$("$door" ensure 2>&1)"
  hash -r 2>/dev/null || true
  case "$out" in
    *'"OK"'*|*'"SKIP"'*) add launchd OK "$(printf '%s' "$out" | grep -m1 '"launchd"' | cut -d'"' -f6)" ;;
    *) add launchd FAIL "$(printf '%s' "$out" | grep -m1 '"launchd"' | cut -d'"' -f6) — bin/engine/launchd-ensure.sh ensure" ;;
  esac
}

# The sweep: steps after "the pinned runtime" (fleet, Gróa, Bilskirnir, the spa) write their own units, so
# the last word is the one writer's. Anything still on a working tree is moved onto the pin, with its old
# line logged (plan 269).
step_units() {
  local door="$SCRIPT_DIR/units.sh" out
  [ -x "$door" ] || { add units SKIP "no bin/engine/units.sh in this tree"; return; }
  have systemctl || { add units SKIP "no systemd on this host — units are another platform layer's business (Rule 05)"; return; }
  if [ "$CHECK" = 1 ]; then
    if "$door" check >/dev/null 2>&1; then add units OK "every Ymir unit and launcher is on the pin and in the register"
    else add units WARN "a unit or launcher is off the pin — a full run moves it (bin/engine/units.sh check names it)"; fi
    return
  fi
  if out="$("$door" write 2>&1)"; then add units OK "every Ymir unit and launcher written against the pin"
  else add units WARN "$(printf '%s' "$out" | grep -m1 'FAIL' | tr -d '"') — bin/engine/units.sh check names it"; fi
}

# ── 1. prereqs ───────────────────────────────────────────────────────────────
#
# Self-healing: `bin/engine/prereq-ensure.sh` provisions what it can in user space
# (bun, uv, mcp<2) with no sudo. Anything it cannot do is reported with an
# exact command. engram is OPTIONAL and reported honestly, never as a failure.
ENGRAM_PY=""
step_prereqs() {
  # Provision only what THIS role owes (plan 51 P1 · the components table). A
  # `hand` — the phone — owns `core` alone: it builds no visualizer, so it owes no
  # bun (and Android ships none), and it runs no sandbox, so it owes no
  # docker/podman. Requiring either on a hand is how a phone install hung at step
  # 2/27; the role table already answers the question.
  local need_bun=0 need_engine=0 need_well=0
  role_has dev && need_bun=1
  { role_has forge || role_has dev; } && need_engine=1
  { role_has heart || role_has dev; } && need_well=1
  if [ "$CHECK" = 0 ] && [ -x "$SCRIPT_DIR/prereq-ensure.sh" ]; then
    [ "$need_bun" = 1 ] && "$SCRIPT_DIR/prereq-ensure.sh" bun >/dev/null 2>&1 || true
    "$SCRIPT_DIR/prereq-ensure.sh" uv  >/dev/null 2>&1 || true
    "$SCRIPT_DIR/prereq-ensure.sh" mcp >/dev/null 2>&1 || true
    "$SCRIPT_DIR/prereq-ensure.sh" gitleaks >/dev/null 2>&1 || true
    "$SCRIPT_DIR/prereq-ensure.sh" tea >/dev/null 2>&1 || true
    # bun installs to ~/.bun/bin. Adopt it for THIS run, then write it where the NEXT shell
    # reads it — a validator or a unit that cannot see bun reports it missing on a host that
    # has it (measured on a clean Windows/WSL2 seat, 2026-11-03; RULES/25 PROBE, NEVER ASSUME).
    [ -x "$HOME/.bun/bin/bun" ] && export PATH="$HOME/.bun/bin:$PATH"
    [ -x "$HOME/.local/bin/uv" ] && export PATH="$HOME/.local/bin:$PATH"
    "$SCRIPT_DIR/prereq-ensure.sh" --persist-path >/dev/null 2>&1 || true
  fi
  local miss="" engine="" ready="git python3"
  for c in git python3; do have "$c" || miss="$miss $c"; done
  if [ "$need_bun" = 1 ]; then have bun || miss="$miss bun"; ready="$ready bun"; fi
  python3 -c "from mcp.server.fastmcp import FastMCP" >/dev/null 2>&1 || miss="$miss mcp<2"
  # Docker or Podman — whichever this host has; never assume the binary name.
  if [ "$need_engine" = 1 ]; then
    engine="$(ymir_container_engine_name 2>/dev/null || true)"
    [ -n "$engine" ] || miss="$miss docker/podman"
    [ -n "$engine" ] && ready="$ready $engine"
  fi
  have gh || miss="$miss gh"
  # every role: a seat without the scanner commits unscanned
  python3 -I "$SCRIPT_DIR/gitleaks_ensure.py" status >/dev/null 2>&1 || miss="$miss gitleaks"
  python3 -I "$SCRIPT_DIR/tea_ensure.py" status >/dev/null 2>&1 || miss="$miss tea"
  # mcp<2 is needed by every role's harness doors; name it in the OK row too.
  [ -z "$miss" ] && ready="$ready gh mcp<2"
  if [ -n "$miss" ]; then add prereqs WARN "missing:$miss"; else add prereqs OK "$ready"; fi
  # The bash floor (RULES/05): macOS ships bash 3.2, and the doctor, the migrations and the gates need >= 4.
  # Those scripts re-run themselves under the bash found here (ymir_bash_floor); with none, they refuse.
  local b4=""
  if b4="$(ymir_bash4_path 2>/dev/null)"; then
    add bash OK "bash >= 4 at $b4"
  else
    case "$(ymir_os 2>/dev/null)" in
      macos) add bash WARN "only bash ${BASH_VERSION%%(*} — macOS ships 3.2; run: brew install bash" ;;
      *)     add bash WARN "only bash ${BASH_VERSION%%(*} — install bash 4 or newer, or set YMIR_BASH" ;;
    esac
  fi
  # The well engine: a `hand` reaches the heart's well as a door and does not run
  # the engine locally; heart/dev provision it. engram needs Python 3.12/3.13, so
  # prereq-ensure installs it into a compatible interpreter and records which one.
  if [ "$need_well" = 0 ]; then
    add memory-well SKIP "not this machine's role (heart,dev) — the well is the heart's door"
    return 0
  fi
  if [ -x "$SCRIPT_DIR/prereq-ensure.sh" ]; then
    if "$SCRIPT_DIR/prereq-ensure.sh" engram >/dev/null 2>&1; then
      add memory-well OK "engram installed for the engine's Python"
    else
      add memory-well WARN "engram could not be installed — bin/engine/prereq-ensure.sh engram (needs Python 3.12/3.13)"
    fi
  else
    add memory-well SKIP "no prereq-ensure.sh"
  fi
}

# ── 2. workspace tree ────────────────────────────────────────────────────────
step_tree() {
  if [ "$CHECK" = 1 ]; then
    local ok=1
    [ -d "$WORKSPACE/work" ] && [ -d "$WORKSPACE/personal" ] && [ -f "$HOARD/identity/workspaces.yaml" ] && [ -f "$HOARD/identity/projects.yaml" ] || ok=0
    # Phase 3: validate client_of references (plan 128)
    if [ -d "$HOARD/identity/places" ] && [ -x "$SCRIPT_DIR/../identity/place-validate.sh" ]; then
      local place_err
      if ! place_err=$(bash "$SCRIPT_DIR/../identity/place-validate.sh" --all 2>&1); then
        add tree WARN "client_of validation failed — $place_err"
        ok=0
      fi
    fi
    if [ "$ok" = 1 ]; then add tree OK "workspace tree present"; else add tree WARN "workspace tree incomplete"; fi
    return
  fi
  local created=0
  # the five topics of the operator's own shelf (plan 331); companies live in their realm, the daily log
  # in the record — neither is the operator's own material
  for d in personal work marketing meetings outreach; do
    [ -d "$WORKSPACE/$d" ] || { mkdir -p "$WORKSPACE/$d"; created=$((created+1)); }
  done
  mkdir -p "$YMIR_HOME/svartalfaheim" "$HOARD/memory/daily" "$HOARD/identity"
  # The hoard is OUTSIDE the repo (Rule 04): this creates its layout at the
  # resolved root, never in the checkout. Idempotent.
  "$SCRIPT_DIR/../vault/hodd.sh" init >/dev/null 2>&1 || true
  # A missing platform env makes `bin/vault/hodd.sh` fail on a
  # fresh machine; seed an empty one (0600) so the reference always resolves.
  if [ ! -f "$HOARD/secrets/platform.env" ]; then
    mkdir -p "$HOARD/secrets"
    ( umask 077; : >"$HOARD/secrets/platform.env" )
    created=$((created+1))
  fi
  # The files a home must HOLD arrive through their own doors, never from a heredoc here
  # (RULES/42): the identity registers belong to bin/identity/registers-seed.sh, and every
  # other shape to bin/engine/home-seed.sh, which walks .agents/home-contract.yaml. Two
  # writers of one file is how a template and an install drift apart — measured 2026-11-02:
  # this step wrote `workspaces.yaml` inline, in a shape its own shipped template did not teach.
  if seeded=$(bash "$SCRIPT_DIR/home-seed.sh" 2>&1); then
    created=$((created + $(printf '%s' "$seeded" | grep -c '^home-seed: seeded ' || true)))
  else
    add tree WARN "the home contract could not be seeded — $(printf '%s' "$seeded" | tail -1)"
  fi
  add tree OK "workspace/{personal} · companies · registries · hoard (outside the repo) (created $created)"
}

# ── 2b. the client register — a company we SERVE is never a house we ARE ──────
# Plan 128. `companies.yaml` holds the houses the operator IS; `clients.yaml` holds the
# companies a house SERVES. They are two facts, so they are two files, and each arrives
# from its template in registry/ — one source each, never a heredoc in this script.
#
# The relation is the point: a place that declares `client_of: <house>` must resolve
# against a register that exists. `place-validate.sh --all` is the one door that decides
# that, so the install cannot disagree with the operator's own check. A refusal here is a
# RED naming the file and the fix — absent is not a shrug (plan 128 §4 phase 3).
step_clients() {
  local id="$HOARD/identity"
  local made=0 seeded="" out why
  if [ "$CHECK" = 0 ]; then
    # One owner for the copy — bin/identity/registers-seed.sh — and one template per fact
    # on the registry shelf. An existing register is never touched.
    out="$(YMIR_HOME="$YMIR_HOME" bash "$ROOT/bin/identity/registers-seed.sh" 2>&1)" || true
    made="$(printf '%s' "$out" | grep -c 'seeded ' || true)"
    [ "$made" -gt 0 ] && seeded=" · seeded $made register file(s) from registry/"
  fi

  # The register's SHAPE: a bad one is refused by the door that owns it, never read
  # speculatively by this step.
  if [ -f "$id/clients.yaml" ]; then
    if out="$(YMIR_HOME="$YMIR_HOME" bash "$ROOT/bin/identity/clients.sh" validate 2>&1)"; then
      :
    else
      add clients FAIL "hodd/identity/clients.yaml has a bad shape — $(printf '%s' "$out" | head -1) (fix: state is lead|prospect|active|paused|ended, served_by names a house)"
      return 0
    fi
  fi

  # The places that POINT at the register. `place-validate.sh --all` is the one door
  # that decides a place's relation, so this step cannot disagree with the operator.
  if [ -d "$id/places" ]; then
    if out="$(YMIR_HOME="$YMIR_HOME" bash "$ROOT/bin/identity/place-validate.sh" --all 2>&1)"; then
      if [ -f "$id/clients.yaml" ]; then
        add clients OK "${out##*$'\n'}$seeded"
      else
        add clients WARN "no clients register at hodd/identity/clients.yaml — nothing to resolve yet$seeded (a real run seeds it from registry/clients.yaml.example)"
      fi
    else
      why="$(printf '%s' "$out" | grep -m1 '^FAIL ' | sed 's/^FAIL  *//')"
      add clients FAIL "${why:-a place was refused — run bin/identity/place-validate.sh --all to see it}"
    fi
    return 0
  fi
  if [ -f "$id/clients.yaml" ]; then
    add clients OK "register present$seeded · no places shelf to resolve"
  else
    add clients SKIP "no register yet and no places — nothing to resolve$seeded"
  fi
}

# ── 2a. the home the operator chooses ────────────────────────────────────────
# Everything private — docs, secrets, identity, projects, workspaces, memory —
# lives in ONE place the operator owns, and it is the operator's to name. A real
# interactive run asks once and records the answer under ~/.config/ymir/home, so
# every later script resolves the same home without being told again. --check
# never writes; --yes takes what is already recorded (or the documented default).
home_mac_warn() {  # a Mac home under a TCC-protected folder starves every launchd agent
  case "$(uname -s 2>/dev/null)" in Darwin*) ;; *) return 0 ;; esac
  case "$YMIR_HOME" in
    "$HOME/Documents"/*|"$HOME/Desktop"/*|"$HOME/Downloads"/*|"$HOME/Library/Mobile Documents"/*)
      add home-mac WARN "the home is under a macOS-protected folder ($YMIR_HOME) — background services cannot open it; move it (e.g. ~/ymirhome) and record it with YMIR_HOME=<path> bin/engine/ymir-install.sh" ;;
  esac
}

step_home() {
  local rec="" chosen=""
  home_mac_warn
  ymir_home_record rec
  if [ -n "${YMIR_HOME:-}" ] && [ "$CHECK" = 1 ]; then add home OK "home: $YMIR_HOME"; return; fi
  if [ -n "$rec" ]; then
    add home OK "home: $YMIR_HOME (the choice recorded at installation)"
    return
  fi
  if [ "$ASSUME_YES" = 1 ] || [ ! -t 0 ]; then
    # Lay the home out before anything else reads it: a fresh operator who was told "everything private lives in
    # your home" should not then be handed an empty directory to design (his word, 2026-11-02).
    if [ "$CHECK" = 0 ] && [ -x "$ROOT/bin/engine/home-seed.sh" ]; then
      YMIR_HOME="$YMIR_HOME" bash "$ROOT/bin/engine/home-seed.sh" --yes ${ASSUME_YES:+} >/dev/null 2>&1 || true
    fi
    if ymir_home_record_set "$YMIR_HOME" 2>/dev/null; then
      add home OK "home: $YMIR_HOME (default recorded — change it any time with YMIR_HOME=<path> bin/engine/ymir-install.sh)"
    else
      add home WARN "home: $YMIR_HOME (could not record the choice under $YMIR_CONFIG_DIR — pass YMIR_HOME=<path> to every run)"
    fi
    return
  fi
  printf '\nWhere shall your home live?\n'
  printf 'Everything private is kept there — docs, secrets, identity, projects,\n'
  printf 'workspaces, memory — never in the code tree, never in this package.\n'
  printf 'Home [%s]: ' "$YMIR_HOME"
  IFS= read -r chosen || true
  [ -n "$chosen" ] && YMIR_HOME="${chosen/#\~/$HOME}"
  if [ -e "$YMIR_HOME" ]; then
    printf 'using %s — what is already there is kept; nothing is deleted.\n' "$YMIR_HOME"
  fi
  # Lay the home out now that it has a name, rather than leaving an empty directory to be designed.
  if [ "$CHECK" = 0 ] && [ -x "$ROOT/bin/engine/home-seed.sh" ]; then
    YMIR_HOME="$YMIR_HOME" bash "$ROOT/bin/engine/home-seed.sh" ${ASSUME_YES:+} || true
  fi
  # Re-resolve the roots the choice moved: the hoard within the home, and the
  # workspace tree beneath it. A second run finds the record and never asks again.
  hoard_root HOARD
  WORKSPACE="${YMIR_WORKSPACE:-$YMIR_HOME/life}"
  if ymir_home_record_set "$YMIR_HOME"; then
    add home OK "home: $YMIR_HOME (recorded — later runs need not ask)"
  else
    add home WARN "home: $YMIR_HOME (could not record the choice; pass YMIR_HOME=<path> to every run)"
  fi
}

# ── 2b. app repos (the app split) ────────────────────────────────────────────
# The apps live in their OWN repos (zerwiz/hlidskjalf · hlidskjalf-mobile ·
# odrerir · sessrumnir · smidja), registered in the home registry with a
# `repo: apps/<path>` block. The monorepo never tracks them; installation
# clones each into the tree — never guessing a remote, always reading the
# registry. A present repo is fast-forwarded; a missing one cloned. The smithy
# engine (apps/smidja) is stamped from the cloned factory's templates, exactly
# as install.py does for a target repo.
step_apps() {
  role_gate apps heart,dev "the web surfaces (Hlidskjalf · Óðrerir · Sessrúmnir · Smíðja)" || return 0
  # A packaged install has no apps/ of its own on purpose: the surfaces arrive as
  # dependencies. Cloning the repos into node_modules/@zerwiz/ymir/apps/ is how a
  # hollow directory shadowed a real package, so a package tree clones nothing.
  # A CLONE still clones — that is the shape this step exists for.
  # One repo (plan 35): when the surfaces ship IN this tree there is nothing to
  # clone — the resolver's first shape (`<root>/apps/<surface>`) is already true.
  # The split (2026-11-19): an app with its OWN repo (`contract: 1` in config/app-repos.yaml) is installed into
  # its own home by bin/apps/apps.sh — NEVER cloned into apps/ (the Allfather: "i dont wanna them come into the
  # apps folder anymore"). What this step still clones is an app the registry keeps in this tree that is missing
  # from it; when every such app is present there is nothing to do.
  if [ -f "$ROOT/apps/hlidskjalf/package.json" ]; then
    local _owed=""
    for _id in $(awk '/^- id:/ { if (id != "" && !own && !arch) print id; id=$3; own=0; arch=0 }
                      /^  contract: 1/ { own=1 } /^  status: archived/ { arch=1 }
                      END { if (id != "" && !own && !arch) print id }' "$ROOT/config/app-repos.yaml" 2>/dev/null); do
      _d="$(awk -v want="$_id" '/^- id:/ { id=$3 } id == want && /^  repo: apps\// { print substr($2, 6); exit }' "$ROOT/config/app-repos.yaml")"
      [ -n "$_d" ] && [ ! -e "$ROOT/apps/$_d" ] && _owed="$_owed $_id"
    done
    if [ -z "$_owed" ]; then
      add apps PASS "in-tree — the apps this tree keeps are here; the apps with their own repos install into their own homes (bin/apps/apps.sh)"
      return 0
    fi
  fi
  case "$ROOT" in
    */node_modules/*)
      add apps SKIP "a package install — the surfaces are dependencies (npm i -g @zerwiz/ymir)"
      return 0 ;;
  esac
  local reg="$HOARD/identity/projects.yaml"
  if [ ! -r "$reg" ]; then
    # The fork path: no private hoard — fall back to the PUBLIC app map so a
    # fresh clone still pulls the five surfaces (config/app-repos.yaml).
    reg="$ROOT/config/app-repos.yaml"
  fi
  if [ ! -r "$reg" ]; then
    add apps SKIP "no app registry — neither the hoard's projects.yaml nor config/app-repos.yaml"
    return 0
  fi
  # Parse blocks that carry `repo: apps/<path>` and a `git:` inline dict.
  local entries
  entries=$(awk '
    /^  - id:/ { repo="" }
    /^    repo: apps\// { repo=substr($2, 6) }
    /^    git: / {
      line=$0; host=""; owner=""; grepo=""
      if (match(line, /host: [A-Za-z0-9._-]+/)) host=substr(line, RSTART+6, RLENGTH-6)
      if (match(line, /owner: [A-Za-z0-9_-]+/)) owner=substr(line, RSTART+7, RLENGTH-7)
      if (match(line, /repo: [A-Za-z0-9._-]+/)) grepo=substr(line, RSTART+6, RLENGTH-6)
      if (repo != "" && owner != "" && grepo != "") print repo "|" host "|" owner "|" grepo
      repo=""
    }' "$reg")
  if [ -z "$entries" ]; then
    add apps OK "no apps/ projects registered — nothing to pull"
    return 0
  fi
  local ok=0 skip=0 fail=0 missing=0
  # the apps that left for their own repos (contract: 1 in the public registry), by their old folder
  local moved_rels
  moved_rels="$(awk '/^- id:/ { if (r != "" && own) print r; r=""; own=0 } /^  repo: apps\// { r=substr($2, 6) }
                     /^  contract: 1/ { own=1 } END { if (r != "" && own) print r }' "$ROOT/config/app-repos.yaml" 2>/dev/null)"
  while IFS='|' read -r rel host owner grepo; do
    [ -n "$rel" ] || continue
    if printf '%s\n' "$moved_rels" | grep -qxF "$rel"; then
      add apps OK "$rel has its own home now — installed by bin/apps/apps.sh, never cloned into apps/"; continue
    fi
    local path="$ROOT/apps/$rel"
    if [ "$CHECK" = 1 ]; then
      if [ -d "$path/.git" ]; then add apps OK "$rel present ($owner/$grepo)"; ok=$((ok+1));
      elif [ -d "$path" ]; then add apps WARN "$rel present but not a git clone — re-install to replace"; skip=$((skip+1));
      else add apps WARN "$rel absent — a full run clones $owner/$grepo"; missing=$((missing+1)); fi
      continue
    fi
    if [ -d "$path/.git" ]; then
      if (cd "$path" && git fetch origin 2>/dev/null && git merge --ff-only origin/main >/dev/null 2>&1); then add apps OK "$rel up to date ($owner/$grepo)"; ok=$((ok+1));
      else add apps OK "$rel present ($owner/$grepo; pull refused — local changes?)"; skip=$((skip+1)); fi
    elif [ -d "$path" ]; then
      add apps WARN "$rel present but not a git clone — move $path aside and re-run"; skip=$((skip+1))
    else
      local url="https://github.com/$owner/$grepo.git"
      if git clone -q "$url" "$path" 2>/dev/null; then add apps OK "$rel cloned ($owner/$grepo)"; ok=$((ok+1));
      else add apps WARN "$rel clone failed — run: git clone $url $path"; fail=$((fail+1)); fi
    fi
  done <<< "$entries"
  # The smithy engine: apps/smidja is stamped from the cloned factory's
  # templates (the monorepo tracks neither). The config template follows.
  local factory="$ROOT/apps/smidja-factory" eng="$ROOT/apps/smidja"
  if [ "$CHECK" = 0 ] && [ -d "$factory/templates/smidja" ] && [ ! -e "$eng/smidja_modules" ]; then
    mkdir -p "$eng"
    cp -rn "$factory/templates/smidja/." "$eng/" 2>/dev/null
    [ -f "$factory/templates/smidja.config.yaml" ] && { mkdir -p "$eng/smidja_smidja_config"; cp -n "$factory/templates/smidja.config.yaml" "$eng/smidja_smidja_config/smidja.config.yaml" 2>/dev/null; }
    add apps OK "smidja engine stamped into apps/smidja"
  fi
  if [ "$fail" -gt 0 ]; then add apps WARN "$fail app clone(s) failed (offline?)"; fi
}

# ── 2b2. the AppArmor profile for Electron and bwrap ──────────────────────────
# Ubuntu restricts unprivileged user namespaces (apparmor_restrict_unprivileged_userns=1).
# One shipped profile covers the apps home, the pin's releases and bwrap; the installer
# renders it and seats it when it can (non-interactive sudo), else names the one-time command.
step_apparmor() {
  role_gate apparmor heart,forge,dev "the AppArmor profile Electron and bwrap need" || return 0
  local door="$SCRIPT_DIR/../apps/apps.py"
  [ -f "$door" ] || { add apparmor SKIP "no apps door"; return 0; }
  local knob="${YMIR_USERNS_KNOB:-/proc/sys/kernel/apparmor_restrict_unprivileged_userns}"
  [ -r "$knob" ] && [ "$(cat "$knob" 2>/dev/null)" = 1 ] || {
    add apparmor PASS "user namespaces are not restricted here — no profile needed"; return 0; }
  local json row state command detail
  if [ "$CHECK" = 1 ]; then
    json="$(python3 "$door" apparmor --check --json 2>/dev/null)"
  else
    json="$(python3 "$door" apparmor --json 2>/dev/null)"
  fi
  row="$(printf '%s' "$json" | python3 -c 'import json,sys
r=json.load(sys.stdin)[0]
print("\t".join([r.get("state",""), r.get("command",""), r.get("detail","")]))' 2>/dev/null)"
  IFS=$'\t' read -r state command detail <<<"$row"
  case "$state" in
    ok) add apparmor OK "seated — covers Electron and bwrap" ;;
    skip) add apparmor PASS "$detail" ;;
    *)
      if [ "$CHECK" = 0 ] && [ -n "$command" ] && sudo -n true 2>/dev/null; then
        local out="${XDG_CONFIG_HOME:-$HOME/.config}/ymir/apparmor-ymir-apps"
        local seat="${YMIR_APPARMOR_DIR:-/etc/apparmor.d}/ymir-apps"
        if sudo -n cp "$out" "$seat" 2>/dev/null && sudo -n apparmor_parser -r "$seat" 2>/dev/null; then
          add apparmor OK "seated at $seat — covers Electron and bwrap"; return 0
        fi
      fi
      add apparmor WARN "${detail:-profile missing} — one-time: $command" ;;
  esac
}

# ── 3. engines ───────────────────────────────────────────────────────────────
step_engines() {
  [ "$SKIP_ENGINES" = 1 ] && { add engines SKIP "--skip-engines"; return; }
  if [ "$CHECK" = 1 ]; then
    local has=""
    have treehouse && has="$has treehouse"
    have no-mistakes && has="$has no-mistakes"
    { [ -d "$ROOT/node_modules/@ai-hero/sandcastle" ] || have sandcastle; } && has="$has sandcastle"
    if [ -n "$has" ]; then add engines OK "present:$has"; else add engines WARN "none present"; fi
    return
  fi
  local got=""
  if have treehouse; then got="$got treehouse"; else
    if curl -fsSL https://kunchenguid.github.io/treehouse/install.sh 2>/dev/null | sh >/dev/null 2>&1 && have treehouse; then got="$got treehouse"; fi
  fi
  if have no-mistakes; then got="$got no-mistakes"; else
    if curl -fsSL https://raw.githubusercontent.com/kunchenguid/no-mistakes/main/docs/install.sh 2>/dev/null | sh >/dev/null 2>&1 && have no-mistakes; then got="$got no-mistakes"; fi
  fi
  if [ -d "$ROOT/node_modules/@ai-hero/sandcastle" ] || have sandcastle; then got="$got sandcastle"; fi
  if [ -z "$got" ]; then add engines WARN "none installed (offline?) — install manually"; else add engines OK "installed:$got"; fi
}

# ── 3a2. the Pi agent + local models ────────────────────────────────────────
# Ensure pi and the Pi packages Ymir needs (pi-mcp-adapter, pi-web-access —
# Pi has no native MCP/web support), detect the local llama.cpp rail actually
# here (never assume one), and seed
# ~/.pi/agent/models.json only when the operator has none.
# ── 3a2a. The work road (plan 365) ───────────────────────────────────────────
# Two questions, asked once: where the road runs (solo | fleet | offline) and which models do the work (free
# hosted models by default). Non-interactive installs take the defaults silently. Written to the ONE dispatch
# config in the home; `ymir work mode` and `ymir work models` change it later.
step_work() {
  [ -f "$SCRIPT_DIR/../fleet/work.py" ] || { add work SKIP "no work.py"; return; }
  if [ "$CHECK" = 1 ]; then add work OK "would ask mode + models once (defaults: solo, free models)"; return; fi
  local said yes=""; { [ "$ASSUME_YES" = 1 ] || [ ! -t 0 ]; } && yes="--yes"
  if said="$(python3 "$SCRIPT_DIR/../fleet/work.py" init $yes 2>&1 | tail -1)"; then add work OK "$said"; else add work WARN "the work road was not seated: $said"; fi
}

step_models() {
  role_gate models forge,dev "the harness (pi) and its local models" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add models SKIP "--skip-engines"; return; }
    # The user's OWN models, read from the ROOT pi home — never assumed. A roster can
    # name a model this machine has never seen, and nothing in the report said so.
    if [ -x "$SCRIPT_DIR/../model/models-report.sh" ]; then
      msum="$("$SCRIPT_DIR/../model/models-report.sh" 2>/dev/null)"
      if [ -n "$msum" ]; then
        add models-config OK "the user's models — $msum"
      else
        add models-config WARN "no models.json in the root pi home — the user's models are unread"
      fi
  if [ "$CHECK" = 1 ]; then add models OK "would ensure pi + packages and detect local models"; return; fi
  if [ -x "$SCRIPT_DIR/../pi/pi-ensure.sh" ]; then
    if "$SCRIPT_DIR/../pi/pi-ensure.sh" ensure --install >/dev/null 2>&1; then add models OK "pi + packages present";
    else add models WARN "pi or a Pi package missing — run bin/pi/pi-ensure.sh install"; fi
  else
    add models SKIP "no pi-ensure.sh"
  fi
  if [ -x "$SCRIPT_DIR/../model/models-detect.sh" ]; then
    local detected
    detected="$("$SCRIPT_DIR/../model/models-detect.sh" --json 2>/dev/null | python3 -c 'import json,sys;print(",".join(json.load(sys.stdin).get("providers",{}).keys()))' 2>/dev/null)"
    add models OK "local runtimes: ${detected:-none}"
    fi
    if [ ! -f "$HOME/.pi/agent/models.json" ]; then
      "$SCRIPT_DIR/../model/models-detect.sh" --write >/dev/null 2>&1 && add models OK "seeded ~/.pi/agent/models.json (was absent)"
    fi
  fi
  if [ -x "$SCRIPT_DIR/../model/model-hardware.sh" ]; then
    "$SCRIPT_DIR/../model/model-hardware.sh" >/dev/null 2>&1 && add models OK "profiled this machine (data/local-models.md; online research left for Brokk)"
  fi
}

# ── 3a2b. Hnoss, the design door ────────────────────────────────────────────
# The OpenDesign MCP bridge is SEATED here — the shipped launcher, the pi MCP entry and
# its own Bifrost model door — so a design generation reaches the provider pi itself
# uses. Before 2026-11-10 that launcher was a hand-file in ~/.local/bin: no install
# seated it, no update mended it, and it paired the local rail with an online model,
# so every design generation died silently. A machine with no design studio owes
# nothing and reports a clean skip.
step_hnoss() {
  local hn="$SCRIPT_DIR/../pi/hnoss-ensure.sh"
  [ -x "$hn" ] || { add hnoss SKIP "no bin/pi/hnoss-ensure.sh"; return 0; }
  if [ "$CHECK" = 1 ]; then add hnoss OK "would seat the Hnoss model door + pi MCP entry"; return; fi
  if "$hn" ensure --install >/dev/null 2>&1; then add hnoss OK "model door + pi MCP entry seated"
  else add hnoss WARN "not seated — run bin/pi/hnoss-ensure.sh ensure --install (it names the refusal)"; fi
}

# ── 3a3. the local model: engine, the user's model, pi, ymir ────────────────
# Installation stands a local brain up for THIS hardware (plan 57). It ADOPTS an
# existing CUDA llama.cpp engine (never rebuilds what stands), chooses the best
# model that fits the PROBED hardware, fetches it (consent first), wires pi, and
# registers the same model with Ymir in the hoard — one model road. When a local
# server already serves models, nothing is downloaded: the operator's registered
# model is adopted. Loud refusals throughout; never a silent skip.
step_local_model() {
  role_gate local-model forge,dev "the model rail" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add local-model SKIP "--skip-engines"; return; }
  [ "${YMIR_SKIP_LOCAL_MODEL:-0}" = 1 ] && { add local-model SKIP "YMIR_SKIP_LOCAL_MODEL=1"; return; }

  # 1. the engine — adopt what stands, build only when none.
  if [ ! -x "$SCRIPT_DIR/../model/llama-ensure.sh" ]; then add local-model SKIP "no llama-ensure.sh"; return; fi
  local eng
  if eng="$("$SCRIPT_DIR/../model/llama-ensure.sh" ensure 2>&1)"; then
    [ "$CHECK" = 1 ] && add local-model OK "engine would stand (adopt/build) CUDA llama-server" \
                     || add local-model OK "engine: $(printf '%s' "$eng" | awk -F'\",\"' '/"(adopt|built)"/{print $3; exit}')"
  else
    add local-model WARN "engine: $(printf '%s' "$eng" | tail -1)"
    return
  fi

  # 2. the model. If a local rail already serves models, ADOPT the registered one
  #    (no download); else fit one to the probed hardware and fetch it by consent.
  local provider model base url served="" key=""
  provider="$("$SCRIPT_DIR/../fleet/agents-config.sh" default --provider 2>/dev/null || true)"
  model="$("$SCRIPT_DIR/../fleet/agents-config.sh" default --model 2>/dev/null || true)"
  base="$([ -n "$provider" ] && "$SCRIPT_DIR/../fleet/agents-config.sh" provider-url "$provider" 2>/dev/null || true)"
  [ -n "$base" ] || base="http://127.0.0.1:8080/v1"
  url="${base%/}/models"
  # The rail is keyed: read the provider's key from the operator's pi auth (a
  # reference, never a value in the tree), else the hoard env.
  key="$(python3 - "$HOME/.pi/agent/auth.json" "$provider" <<'PY' 2>/dev/null
import json, sys
try: d=json.load(open(sys.argv[1]))
except Exception: sys.exit(0)
p=d.get(sys.argv[2])
print((p.get("key") or p.get("apiKey")) if isinstance(p, dict) else (p if isinstance(p,str) else ""))
PY
)"
  if [ -z "$key" ]; then
    [ -r "$YMIR_ENV_FILE" ] && key="$(. "$YMIR_ENV_FILE" 2>/dev/null; printf '%s' "${LLAMA_SWAP_API_KEY:-}")"
  fi
  if have curl; then
    local -a curl_args=(-fsS --max-time 4)
    [ -n "$key" ] && curl_args+=(-H "Authorization: Bearer $key")
    curl_args+=("$url")
    served="$(curl "${curl_args[@]}" 2>/dev/null | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
ids=[m.get("id") for m in (d.get("data") or []) if m.get("id")]
print(ids[0] if ids else "")' 2>/dev/null)"
  fi

  if [ -n "$served" ]; then
    # A rail stands: register + wire the operator's model (or the first served).
    [ -n "$model" ] || model="$served"
    if [ "$CHECK" = 1 ]; then add local-model OK "rail serves models — would register ${provider}/${model}"; return; fi
    [ -x "$SCRIPT_DIR/../model/model-register.sh" ] && "$SCRIPT_DIR/../model/model-register.sh" --provider "$provider" --model "$model" --base-url "$base" >/dev/null 2>&1
    [ -x "$SCRIPT_DIR/../pi/pi-model-wire.sh" ] && "$SCRIPT_DIR/../pi/pi-model-wire.sh" --provider "$provider" --model "$model" --base-url "$base" --no-prove >/dev/null 2>&1
    add local-model OK "adopted rail model ${provider}/${model} (no download)"
    [ -x "$SCRIPT_DIR/../model/model-tune.sh" ] && "$SCRIPT_DIR/../model/model-tune.sh" --model-id "$model" --dry-run >/dev/null 2>&1 && add local-model-tune INFO "tune available: bin/model/model-tune.sh --model-id ${model}"
    return
  fi

  # No rail: fit a model to this hardware.
  local choice_json choice_id
  if ! choice_json="$("$SCRIPT_DIR/../model/model-fit.sh" --json 2>/dev/null)"; then
    add local-model BLOCKED "no model fits — $( "$SCRIPT_DIR/../model/model-fit.sh" 2>&1 | tail -1 )"
    return
  fi
  choice_id="$(printf '%s' "$choice_json" | python3 -c 'import json,sys;print(json.load(sys.stdin)["choice"]["id"])' 2>/dev/null)"
  [ -n "$choice_id" ] || { add local-model WARN "could not read the fit choice"; return; }

  if [ "$CHECK" = 1 ]; then add local-model OK "would fetch + wire '${choice_id}' for this hardware"; return; fi

  # Consent for the multi-GB download: --yes, or the explicit env door.
  if [ "$ASSUME_YES" != 1 ] && [ "${YMIR_LOCAL_MODEL_CONSENT:-0}" != 1 ]; then
    add local-model CONSENT "would download '${choice_id}' — re-run with --yes or YMIR_LOCAL_MODEL_CONSENT=1"
    return
  fi
  if ! "$SCRIPT_DIR/../model/model-fetch.sh" "$choice_id" --consent >/dev/null 2>&1; then
    add local-model WARN "fetch failed for '${choice_id}' — see bin/model/model-fetch.sh ${choice_id}"
    return
  fi
  add local-model OK "fetched '${choice_id}' into the hoard models dir"
}

# ── 3b. hermes runtime ───────────────────────────────────────────────────────
step_hermes() {
  role_gate hermes forge,dev "the worker runtime (heavy workers)" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add hermes SKIP "--skip-engines"; return; }
  if [ -x "$SCRIPT_DIR/hermes-ensure.sh" ]; then
    if [ "$CHECK" = 1 ]; then
      if "$SCRIPT_DIR/hermes-ensure.sh" status >/dev/null 2>&1; then add hermes OK "present"; else add hermes WARN "absent"; fi
    else
      if "$SCRIPT_DIR/hermes-ensure.sh" ensure --install >/dev/null 2>&1; then add hermes OK "present"; else add hermes WARN "not installed (run bin/engine/hermes-ensure.sh install)"; fi
    fi
  else add hermes SKIP "no hermes-ensure.sh"; fi
}

# ── 3b1b. Snotra, the meeting ear's engine ──────────────────────────────────
# The ear captures on the meeting seat and transcribes with whisper.cpp. The
# engine is per-OS (pacman/apt/build) and the model is fetched once; a seat that
# already carries a whisper build or voxtype is left untouched. The MCP face and
# unit ride the fleet step (bin/fleet/fleet-ensure.sh) — and so does the WATCH
# (snotra-detect), which the fleet step raises by CAPABILITY on any seat with a
# microphone: a call seat owes the ear's watch, a headless heart reports a
# clean skip.
# ── 3b1c. the voice engines: whisper (STT) + piper (TTS) ──────────────────────
# Voice is a machine property: the engines and models live on the host / in the
# hoard. This step ADOPTS what stands and installs what is missing; the whisper
# half is owned by systems/snotra/services/ear/snotra-ensure.sh (one road), so voice-ensure
# delegates it rather than growing a second whisper installer.
step_voice() {
  [ "$SKIP_ENGINES" = 1 ] && { add voice SKIP "--skip-engines"; return; }
  [ "${YMIR_SKIP_VOICE:-0}" = 1 ] && { add voice SKIP "YMIR_SKIP_VOICE=1"; return; }
  local ve="$SCRIPT_DIR/../voice/voice-ensure.sh"
  if [ ! -x "$ve" ]; then add voice SKIP "no bin/voice/voice-ensure.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    if "$ve" status >/dev/null 2>&1; then add voice OK "whisper (STT) + piper (TTS) present (adopted)"
    else add voice DO "would install whisper.cpp (STT) + piper (TTS) + models"; fi
    return
  fi
  if "$ve" ensure --install >/dev/null 2>&1; then
    add voice OK "whisper (STT) + piper (TTS) present"
  else
    add voice WARN "voice engine or model missing (run bin/voice/voice-ensure.sh install)"
  fi
}

step_snotra() {
  role_gate snotra heart,dev "the meeting ear" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add snotra SKIP "--skip-engines"; return; }
  if [ ! -x "$SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh" ]; then add snotra SKIP "no snotra-ensure.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    if "$SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh" status >/dev/null 2>&1; then add snotra OK "whisper engine + model present"; else add snotra WARN "engine or model missing"; fi
    return
  fi
  if "$SCRIPT_DIR/../../systems/snotra/services/ear/snotra-ensure.sh" ensure --install >/dev/null 2>&1; then
    add snotra OK "whisper engine + model present"
  else
    add snotra WARN "engine or model missing (run systems/snotra/services/ear/snotra-ensure.sh install)"
  fi
  # The lifecycle skeleton, agnostic: shelf, operator template, register, framework,
  # cron. Never a company or a participant.
  if [ -x "$SCRIPT_DIR/../../systems/snotra/services/record/snotra-init.sh" ]; then
    if "$SCRIPT_DIR/../../systems/snotra/services/record/snotra-init.sh" apply >/dev/null 2>&1; then
      add snotra-meetings OK "meetings shelf + framework + cron skeleton"
    else
      add snotra-meetings WARN "run systems/snotra/services/record/snotra-init.sh apply"
    fi
  fi
}

# ── 3b1c. Ratatoskr — the A2A mesh engine (a2abridge) ───────────────────────
# The mesh is the MIT engine **a2abridge**: a local directory daemon every
# agent announces to (:7777), plus the MCP bridge that gives each harness the
# a2a tools. The heart's A2A *node* (:8301) is a fleet service (step_fleet);
# THIS step seats the engine and wires it, so a fresh install is a mesh of one
# with no hand-copy — and Eir can repair it (bin/agents/eir-doctor.sh a2abridge).
step_a2a() {
  role_gate a2a heart,dev "the A2A mesh directory" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add a2a SKIP "--skip-engines"; return; }
  if [ ! -x "$SCRIPT_DIR/../bridge/a2abridge-ensure.sh" ]; then add a2a SKIP "no a2abridge-ensure.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    if "$SCRIPT_DIR/../bridge/a2abridge-ensure.sh" status >/dev/null 2>&1; then add a2a OK "engine + directory present"; else add a2a WARN "engine absent (run bin/bridge/a2abridge-ensure.sh ensure --install)"; fi
    return
  fi
  # The ensure's own post-start probe can race the daemon's first bind, so the
  # truth is the status check AFTER it, never its exit alone.
  "$SCRIPT_DIR/../bridge/a2abridge-ensure.sh" ensure --install >/dev/null 2>&1 || true
  if "$SCRIPT_DIR/../bridge/a2abridge-ensure.sh" status >/dev/null 2>&1; then
    add a2a OK "engine + directory up"
  else
    add a2a WARN "engine absent — run bin/bridge/a2abridge-ensure.sh ensure --install (offline?)"
  fi
  if [ -x "$SCRIPT_DIR/../bridge/a2a-mcp.sh" ] && "$SCRIPT_DIR/../bridge/a2a-mcp.sh" install >/dev/null 2>&1; then
    add a2a-mcp OK "a2abridge + the well door wired into pi + opencode"
  else
    add a2a-mcp WARN "run bin/bridge/a2a-mcp.sh install to wire the mesh"
  fi
  # The relay (plan 303 §12.3 step 4, §15.4): one user unit per PERSON, never per agent. It is
  # seated here so a fresh install has the loop, and re-seated by every update — the unit
  # itself refuses to serve a machine with no live arm holder (RULES/55).
  if [ -x "$SCRIPT_DIR/../engine/units.sh" ] && "$SCRIPT_DIR/../engine/units.sh" write ratatoskr-relay >/dev/null 2>&1; then
    add ratatoskr-relay OK "the wake-and-return loop is seated (user unit)"
  else
    add ratatoskr-relay WARN "run bin/engine/units.sh write ratatoskr-relay"
  fi
}

# ── 3b2. Sessrúmnir desktop GUI ──────────────────────────────────────────────
# The seat-hall: a vendored, re-themed fork of pi-desktop (Apache-2.0) at
# apps/sessrumnir. Deps are never committed; the ensure step installs them on
# first run, exactly as scripts/electron.sh does for the other desktop apps.
step_sessrumnir() {
  role_gate sessrumnir dev "the dev desktop layer" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add sessrumnir SKIP "--skip-engines"; return; }
  if [ -x "$SCRIPT_DIR/../desktop/sessrumnir-ensure.sh" ]; then
    if [ "$CHECK" = 1 ]; then
      if "$SCRIPT_DIR/../desktop/sessrumnir-ensure.sh" status >/dev/null 2>&1; then add sessrumnir OK "ready"; else add sessrumnir WARN "not ready (run bin/desktop/sessrumnir-ensure.sh install)"; fi
    else
      if "$SCRIPT_DIR/../desktop/sessrumnir-ensure.sh" ensure --install >/dev/null 2>&1; then add sessrumnir OK "ready"; else add sessrumnir WARN "not ready — run bin/desktop/sessrumnir-ensure.sh install"; fi
    fi
  else add sessrumnir SKIP "no sessrumnir-ensure.sh"; fi
}

# ── 3b3. Bilskirnir, the business hall ──────────────────────────────────────
# apps/bilskirnir (plan 259): Bot HQ's face, Vár answering through her own Hermes home. Its one setup
# door renders her soul from the home, writes the managed .env block, installs the dependencies from the
# lock files and seats the launcher entry. Gróa re-runs the same door after every fast-forward; Eir reads
# its --check. The hall is the operator's (dev) and, later, the always-on host's (heart).
step_bilskirnir() {
  role_gate bilskirnir heart,dev "the business hall" || return 0
  [ "$SKIP_ENGINES" = 1 ] && { add bilskirnir SKIP "--skip-engines"; return; }
  local door="$ROOT/apps/bilskirnir/setup.sh"
  if [ ! -x "$door" ]; then
    # The hall has left this tree for its own repo (the split, 2026-11-19): it installs into its own home.
    if [ -x "$ROOT/bin/apps/apps.sh" ]; then
      if [ "$CHECK" = 1 ]; then
        if "$ROOT/bin/apps/apps.sh" check bilskirnir >/dev/null 2>&1; then add bilskirnir OK "installed in its own home (bin/apps/apps.sh)"
        else add bilskirnir WARN "not installed or red — a full run installs it (bin/apps/apps.sh install bilskirnir)"; fi
      elif [ "$NO_DESKTOP" = 1 ] && BILSKIRNIR_DESKTOP=0 "$ROOT/bin/apps/apps.sh" install bilskirnir >/dev/null 2>&1; then add bilskirnir OK "installed in its own home (no launcher: --no-desktop)"
      elif [ "$NO_DESKTOP" != 1 ] && "$ROOT/bin/apps/apps.sh" install bilskirnir >/dev/null 2>&1; then add bilskirnir OK "installed in its own home — open it from the launcher or ymir-app bilskirnir"
      else add bilskirnir WARN "the install did not finish — run bin/apps/apps.sh install bilskirnir"; fi
    else
      add bilskirnir SKIP "no apps/bilskirnir/setup.sh in this tree and no bin/apps/apps.sh"
    fi
    return
  fi
  if [ "$CHECK" = 1 ]; then
    if "$door" --check >/dev/null 2>&1; then add bilskirnir OK "current (apps/bilskirnir/setup.sh --check)"
    else add bilskirnir WARN "stale — a full run executes apps/bilskirnir/setup.sh"; fi
  else
    local desk=1; [ "$NO_DESKTOP" = 1 ] && desk=0
    if BILSKIRNIR_DESKTOP="$desk" "$door" >/dev/null 2>&1; then add bilskirnir OK "ready — open it with apps/bilskirnir/start.sh"
    else add bilskirnir WARN "setup did not finish — run apps/bilskirnir/setup.sh"; fi
  fi
}

# ── 3c. Þjazi backend (herdr-first) ──────────────────────────────────────────
# Ymir spawns agents into terminal panes, so a backend must exist. herdr is
# preferred (protocol 14+, presentation spaces at 0.8.0+); tmux is an accepted
# reference backend. Never a silent fallback — a missing backend is reported.
step_backend() {
  if [ ! -x "$SCRIPT_DIR/../seat/herdr-ensure.sh" ]; then add backend SKIP "no herdr-ensure.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    if out="$("$SCRIPT_DIR/../seat/herdr-ensure.sh" status 2>&1)"; then
      local b; b="$(printf '%s' "$out" | grep -oE '"(herdr|tmux|none)"' | head -1 | tr -d '"')"
      add backend OK "$b"
    else
      add backend WARN "no terminal backend (install herdr or tmux)"
    fi
  else
    if "$SCRIPT_DIR/../seat/herdr-ensure.sh" ensure --install >/dev/null 2>&1; then
      local b; b="$( "$SCRIPT_DIR/../seat/herdr-ensure.sh" status 2>&1 | grep -oE '"(herdr|tmux|none)"' | head -1 | tr -d '"' )"
      add backend OK "$b"
    else
      add backend WARN "no terminal backend — install herdr or tmux"
    fi
  fi
}

# ── 3d. host integration ─────────────────────────────────────────────────
# Learn the machine and place the desktop apps on EVERY host; the Omarchy-specific
# extras (the post-update hook) apply only when Omarchy is present. A non-Omarchy
# host still gets host learning and desktop placement — this is not a bonus for
# Omarchy, it is part of a normal install.
# ── 3b. the Omarchy installation layer (Rule 05) ─────────────────────────────
# Ymir is Omarchy-first: the desktop integration is a LAYER beside the portable
# core, and it owns its own installer. The core calls it here and reports one
# line; everything inside is the layer's business.
step_omarchy() {
  role_gate omarchy dev "the dev desktop layer" || return 0
  if [ ! -x "$SCRIPT_DIR/../host/omarchy-install.sh" ]; then add omarchy SKIP "no omarchy-install.sh"; return 0; fi
  if [ "$CHECK" = 1 ]; then
    "$SCRIPT_DIR/../host/omarchy-install.sh" --check >/dev/null 2>&1
  else
    "$SCRIPT_DIR/../host/omarchy-install.sh" >/dev/null 2>&1
  fi
  rc=$?
  if [ "$rc" = 0 ]; then
    if [ -d /usr/share/omarchy ]; then add omarchy OK "layer applied (sense · hook · plugins · desktops · editor · alarm · backend)"
    else add omarchy SKIP "not an Omarchy host — the core runs without this layer"; fi
  else
    add omarchy WARN "layer reported a failing step — run bin/host/omarchy-install.sh to see which"
  fi
}

step_host() {
  # Core host learning: sense THIS machine on EVERY host with the portable
  # sensor (Rule 05). The Omarchy-specific RECORDING (omarchy-sense observe), the
  # post-update hook, desktop placement, the plugin offer, and the desktop alarm
  # channel belong to the Omarchy layer and are applied by step_omarchy; nothing
  # here assumes Omarchy.
  local seen="unknown"
  if [ -x "$SCRIPT_DIR/../host/host-sense.sh" ]; then
    # host-sense TOON row 2 is: os, id, family, session, desktop
    local row; row="$("$SCRIPT_DIR/../host/host-sense.sh" 2>/dev/null | sed -n '2p')"
    [ -n "$row" ] && seen="$(printf '%s' "$row" | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//; s/","/ \/ /g')"
  fi
  add host OK "host sensed: ${seen}"

  # The Eindri dispatch profile (D4, 2026-09-24). A shipped template that still
  # carries unfilled model tokens must never steer dispatch, and install must
  # not leave the template to look active. Derive a REAL profile from this
  # machine (config/agents.yaml + the pi catalog) into the hoard's config dir
  # once; the private override wins over the repo file thereafter.
  if [ -x "$SCRIPT_DIR/../fleet/dispatch-profile.sh" ] && [ -n "${HOARD:-}" ]; then
    local hoprofile="$HOARD/config/eindri-dispatch.json"
    if [ -f "$hoprofile" ]; then
      add dispatch-profile OK "kept (private override at $hoprofile)"
    elif [ "$CHECK" = 1 ]; then
      add dispatch-profile OK "derived at install (private override: $hoprofile)"
    elif mkdir -p "$HOARD/config" && "$SCRIPT_DIR/../fleet/dispatch-profile.sh" derive --out "$hoprofile" >/dev/null 2>&1; then
      add dispatch-profile OK "derived from this machine: $hoprofile"
    else
      add dispatch-profile WARN "could not derive $hoprofile (is config/agents.yaml present and pi installed?)"
    fi
  fi

  # The operator's own agent setup, seeded from the tracked template into the
  # home's settings dir — settings are the operator's, never the package's.
  # Idempotent: the seeded file is private and is never overwritten once set.
  # --check writes nothing, so it only reports. The template is code, so it is
  # read from wherever the tree keeps it: `config/` in a clone (a symlink the
  # npm tarball cannot carry), else `.agents/config/`.
  if [ -e "$YMIR_SETTINGS_DIR/agents.yaml" ]; then
    add agents-config OK "kept (private, never overwritten)"
    return 0
  fi
  local tpl="$ROOT/config/agents.yaml.example"
  [ -r "$tpl" ] || tpl="$ROOT/.agents/config/agents.yaml.example"
  if [ "$CHECK" = 1 ]; then
    add agents-config WARN "not seeded yet — a real run writes $YMIR_SETTINGS_DIR/agents.yaml"
  elif [ -r "$tpl" ] && mkdir -p "$YMIR_SETTINGS_DIR" && cp "$tpl" "$YMIR_SETTINGS_DIR/agents.yaml" 2>/dev/null; then
    add agents-config OK "seeded $YMIR_SETTINGS_DIR/agents.yaml from the template"
  else
    add agents-config WARN "could not seed $YMIR_SETTINGS_DIR/agents.yaml"
  fi
}



# ── the machine's profile (2026-10-20) ───────────────────────────────────────
# Probe what this box actually is before installing anything for it: OS, GPU,
# RAM, disk, tools, and the capabilities they imply. A missing capability is
# recorded as absent, never assumed (Rule 25).
step_profile() {
  if [ ! -x "$SCRIPT_DIR/../agents/profile.sh" ]; then add profile SKIP "no profile.sh"; return 0; fi
  if [ "$CHECK" = 1 ]; then add profile WARN "not probed in --check"; return 0; fi
  local out; out="$("$SCRIPT_DIR/../agents/profile.sh" probe 2>&1)" || { add profile WARN "$out"; return 0; }
  add profile OK "$(printf '%s' "$out" | tail -1)"
}


# ── the ward (2026-10-20) ────────────────────────────────────────────────────
# Security is measured and ASKED, never silently changed. The install reports the
# findings and writes the decisions; closing a door stays the Allfather's act.
step_ward() {
  if [ "$CHECK" = 1 ]; then add ward WARN "not audited in --check"; return 0; fi
  if [ -x "$SCRIPT_DIR/../ward/verdr.sh" ]; then
    "$SCRIPT_DIR/../ward/verdr.sh" report --no-alert >/dev/null 2>&1 || true
  fi
  if [ -x "$SCRIPT_DIR/../ward/ward-ask.sh" ]; then
    local out rc
    out="$("$SCRIPT_DIR/../ward/ward-ask.sh" 2>&1)"; rc=$?
    if [ "$rc" -eq 3 ]; then add ward WARN "$(printf '%s' "$out" | grep -c '^  "WARD-' | tr -d ' ') decision(s) waiting — bin/ward/ward-ask.sh"
    else add ward OK "nothing above the floor"; fi
  else add ward SKIP "no ward-ask.sh"; fi
}

# ── the seat's name (2026-10-20) ─────────────────────────────────────────────
# A seat must not inherit "Brokk". The roster is the one source; the registry is
# the collision system; --ensure asks, takes YMIR_SEAT_NAME, or refuses loudly.
step_identity() {
  if [ ! -x "$SCRIPT_DIR/../agents/seat-identity.sh" ]; then add identity SKIP "no seat-identity.sh"; return 0; fi
  local host; host="$(hostname -s)"
  if [ "$CHECK" = 1 ]; then add identity WARN "not installed in --check"; return 0; fi
  if [ -x "$SCRIPT_DIR/../agents/name-registry.sh" ]; then
    "$SCRIPT_DIR/../agents/name-registry.sh" scan >/dev/null 2>&1 || true
  fi
  local out rc
  out="$("$SCRIPT_DIR/../agents/seat-identity.sh" --ensure "$host" 2>&1)"; rc=$?
  # the seat's name is a HOME config; render it into every harness AGENTS.md now
  if [ -x "$SCRIPT_DIR/../seat/seat-surface.sh" ]; then "$SCRIPT_DIR/../seat/seat-surface.sh" >/dev/null 2>&1 || true; fi
  if [ -x "$SCRIPT_DIR/../records/weave-features.sh" ]; then "$SCRIPT_DIR/../records/weave-features.sh" --install >/dev/null 2>&1 || true; fi
  if [ "$rc" -eq 0 ]; then add identity OK "$out"; else add identity WARN "$out"; fi
}

# ── 3c-bis. the role — what this machine IS in the fleet (plan 51, P1) ────────
# Role is the one fact every surface derives from: install, update, the MCP
# config, the cron set, the model rail, and dispatch. It is resolved BEFORE the
# step chain (establish_roles) so the chain installs only this role's parts; this
# step reports what was resolved, records it in the fleet registry, and writes
# the machine card into the ONE registry (`hodd/data/machines.md`). A host that
# was nowhere declared and could not be asked is reported LOUDLY as the safe
# body (dev) — never silence, and never the union of every role's parts.
step_role() {
  local host="$ROLE_HOST" roles="$ROLE_SET" link="" card="" detail=""
  if [ ! -x "$SCRIPT_DIR/../fleet/role.sh" ]; then add role SKIP "no role.sh"; return 0; fi
  case "$ROLE_SRC" in
    env|registry|card|declared) detail="role: $roles (source: $ROLE_SRC)" ;;
    *) detail="no role declared — the safe body '$ROLE_SET'" ;;
  esac
  if [ -x "$SCRIPT_DIR/../fleet/topology.sh" ]; then
    link="$("$SCRIPT_DIR/../fleet/topology.sh" 2>/dev/null | sed -nE 's/^  "link","([^"]+)".*/\1/p')"
  fi
  # Record the declared role where the rest of the fleet reads it — a real run
  # only; --check writes nothing. The registry already has it when it answered.
  if [ "$CHECK" = 0 ] && [ "$ROLE_SRC" != registry ]; then
    "$SCRIPT_DIR/../fleet/role.sh" set "$host" "$ROLE_SET" >/dev/null 2>&1 || true
  fi
  if [ "$CHECK" = 0 ]; then card="$(machine_card_write "$host" "$ROLE_SET" "$ROLE_COMPONENTS" "$ROLE_SRC")"; fi
  detail="$detail${link:+ · link: $link} · components: $ROLE_COMPONENTS${card:+ · card: $card}"
  case "$ROLE_SRC" in
    env|registry|card|declared) add role OK "$detail" ;;
    *) add role WARN "$detail — declare it: --role <r>, or bin/fleet/role.sh set $host heart|forge|dev|hand" ;;
  esac
}

# ── 3d. the warden — Heimdall's ssh-key ward ─────────────────────────────────
# The seat admits its entrant by the rune they carry on GitHub
# (github.com/<user>.keys, validated, refreshed every 15 min). One published
# key opens every warded computer, Omarchy or Ubuntu — this is Heimdall's law.
# The ensure surface carries the ward: installs the script to a stable path
# (~/.local/bin), records the operator's GitHub user, fetches + merges the
# keys, and arms the refresh timer. Idempotent; --install may add openssh
# (sudo, system package), never silently.
step_heimdall() {
  if [ ! -x "$SCRIPT_DIR/../host/heimdall-ensure.sh" ]; then add heimdall SKIP "no heimdall-ensure.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    if "$SCRIPT_DIR/../host/heimdall-ensure.sh" status >/dev/null 2>&1; then add heimdall OK "the ward stands — GitHub keys, 15-min refresh"
    else add heimdall WARN "the ward is not armed — a real run installs it"; fi
    return
  fi
  if "$SCRIPT_DIR/../host/heimdall-ensure.sh" ensure --install >/dev/null 2>&1; then
    add heimdall OK "ward armed — GitHub keys admitted, refresh timer live"
  else
    add heimdall WARN "run bin/host/heimdall-ensure.sh ensure --install (needs sudo for openssh?); or seat keys by hand (hodd/docs/ssh)"
  fi
}

# ── 3e. the fleet services (the heart's surfaces) ─────────────────────────────
# well-mcp (the served well) · ratatoskr A2A node · the mill worker · the
# embedding stone · the cards root — raised as user units from tools/, and the
# seat's pi mcp.json pointed at the served well. ROLE-GATED (plan 51): a seat
# rises exactly what its roles owe, one target (ymir.target) pulls the set at
# boot, and a program that cannot rise is a FAILURE with its reason — never a
# warn the install steps past (law, 2026-09-24).
step_fleet() {
  role_gate fleet heart,dev "the record offices and this body's doors" || return 0
  if [ ! -x "$SCRIPT_DIR/../fleet/fleet-ensure.sh" ]; then add fleet SKIP "no fleet-ensure.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    if "$SCRIPT_DIR/../fleet/fleet-ensure.sh" status >/dev/null 2>&1; then add fleet OK "services mapped — role-gated raise on a real run"
    else add fleet WARN "no user manager — a real run raises the role set"; fi
    return
  fi
  if "$SCRIPT_DIR/../fleet/fleet-ensure.sh" ensure >/dev/null 2>&1; then
    add fleet OK "role-owed services raised and verified (ymir.target enabled)"
  else
    add fleet FAIL "a role-owed service could not rise — run bin/fleet/fleet-ensure.sh ensure to see the unit and the reason"
  fi
}

# ── 3f. autoboot (the boot law) ──────────────────────────────────────────────
# Every Ymir program rises at boot, by itself — role-gated. This step asserts
# the two things that make that true: the ONE target is enabled (fleet-ensure
# did it) and the seat's user units survive a reboot (Linger, on a headless
# seat). The Linger value is reported here on EVERY seat — the DoD.
# ── 3g. Gróa, seated (one per install) ───────────────────────────────────────
# The updater arrives WITH the installation, not copied by hand. Her body is
# bin/agents/groa-agent/: a leashed OpenCode agent that wakes daily, asks Gróa's
# hands for a check, and fast-forwards only when they say so. A phone has no
# systemd; a checkout with no systemd is not hers to keep.
step_groa() {
  if [ ! -d "$SCRIPT_DIR/../agents/groa-agent" ]; then add groa SKIP "no groa-agent pack"; return; fi
  if ! have systemctl || [ ! -d /run/systemd/system ]; then add groa SKIP "no systemd on this host — the timer is a seat concern"; return; fi
  if [ "$CHECK" = 1 ]; then
    if systemctl --user list-unit-files groa-agent.timer 2>/dev/null | grep -q groa-agent.timer; then
      add groa OK "her timer is seated — daily wake, leashed"
    else
      add groa WARN "her timer is not seated — a real run seats it"
    fi
    return
  fi
  if "$SCRIPT_DIR/../agents/groa-agent/seat.sh" --quiet >/dev/null 2>&1; then
    add groa OK "seated — one Gróa per install (daily wake, leashed)"
  else
    add groa FAIL "could not seat her — run bin/agents/groa-agent/seat.sh to see why"
  fi
}

step_autoboot() {
  # A phone (Android/Termux) has no systemd and no loginctl; boot units are the
  # heart's concern. Report honestly and never dereference $USER — Termux leaves
  # it unset, and `set -u` turns that into a crash at step 19/27.
  local user="${USER:-$(id -un 2>/dev/null || printf '%s' unknown)}"
  if ! have loginctl || [ ! -d /run/systemd/system ]; then
    add autoboot SKIP "no systemd/loginctl on this host — boot services are the heart's"
    return 0
  fi
  local v=""
  v="$(loginctl show-user "$user" -p Linger 2>/dev/null | sed 's/^Linger=//')"
  case "$v" in yes) ;; *) v="no" ;; esac
  if [ "$CHECK" = 1 ]; then
    add autoboot OK "Linger=$v · would enable ymir.target + assert linger on a real run"
    return
  fi
  # A headless seat (heart/forge/server) has no login to raise its session:
  # without linger, every enabled user unit is dead until someone logs in —
  # and no surface says so. Enable it, or fail with the exact remedy.
  if [ "$v" = no ]; then
    if { [ -z "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ] && [ "$(ymir_os 2>/dev/null || echo other)" != macos ]; }; then
      if loginctl enable-linger "$user" 2>/dev/null; then
        v="$(loginctl show-user "$user" -p Linger 2>/dev/null | sed 's/^Linger=//')"; [ "$v" = yes ] || v="no"
        if [ "$v" = yes ]; then
          add autoboot OK "Linger enabled ($user) — headless boot services will rise"
          return
        fi
      fi
      add autoboot FAIL "Linger=no on a headless seat — boot services would never rise; remedy: sudo loginctl enable-linger $user"
      return
    fi
  fi
  add autoboot OK "Linger=$v — boot is role-gated and proven (bin/engine/ymir-autoboot.sh verify)"
}

# ── 3f2. the arm (plan 392 step 1) ───────────────────────────────────────────
# The heart's arm comes back by itself after a boot; every other machine watches it from outside.
# The side is bin/fleet/role.sh is-heart — a machine with no fleet is its own heart — so this step is
# NOT role-gated: a lone `dev` machine owes the arm too. The arm's unit is enabled here, never
# started: this install may be running inside the session that holds the lock.
step_arm() {
  local door="$SCRIPT_DIR/../seat/arm-seat.sh" out
  [ -x "$door" ] || { add arm SKIP "no bin/seat/arm-seat.sh in this tree"; return; }
  have systemctl || { add arm SKIP "no systemd on this host — the arm's unit is a platform layer's business (Rule 05)"; return; }
  [ "$SKIP_SERVICES" = 1 ] && { add arm SKIP "--skip-services"; return; }
  if [ "$CHECK" = 1 ]; then
    if bash "$SCRIPT_DIR/../fleet/role.sh" is-heart >/dev/null 2>&1; then add arm OK "the heart: a real run enables ymir-arm.service"
    else add arm OK "not the heart: a real run enables ymir-arm-watch.timer"; fi
    return
  fi
  if out="$(bash "$door" install 2>&1)"; then add arm OK "$(printf '%s' "$out" | tail -1 | sed 's/^ymir-arm: //' | tr -d '"')"
  else add arm WARN "$(printf '%s' "$out" | tail -1 | sed 's/^ymir-arm: //' | tr -d '"') — bin/seat/arm-seat.sh install"; fi
}

# ── 4. sandbox image ─────────────────────────────────────────────────────────
step_sandbox() {
  role_gate sandbox forge,dev "Utgard — the build/farm sandbox" || return 0
  local engine; engine="$(ymir_container_engine_name 2>/dev/null || true)"
  if [ -z "$engine" ]; then add sandbox SKIP "no container engine (docker/podman)"; return; fi
  if "$engine" image inspect utgard-runner:latest >/dev/null 2>&1; then
    add sandbox OK "utgard-runner:latest present ($engine)"
  elif [ "$CHECK" = 1 ]; then
    add sandbox WARN "utgard-runner:latest missing (run without --check)"
  else
    # Distinguish "engine not reachable" from "build failed" so the operator gets
    # an actionable message instead of a blanket failure.
    if ! "$engine" info >/dev/null 2>&1; then
      local who; who="$(id -un)"
      if ymir_engine_is_podman 2>/dev/null; then
        add sandbox WARN "rootless podman unreachable — ensure a login session (loginctl enable-linger) and XDG_RUNTIME_DIR are set"
      elif id -nG "$who" 2>/dev/null | grep -qw docker; then
        add sandbox WARN "docker daemon unreachable — log out and back in so the docker group applies"
      else
        add sandbox WARN "docker permission denied — add $who to the docker group, then re-login"
      fi
      return
    fi
    if "$SCRIPT_DIR/../forge/utgard.sh" build >/dev/null 2>&1; then add sandbox OK "utgard-runner:latest built ($engine)"; else add sandbox WARN "image build failed (see $engine)"; fi
  fi
}

# ── 5. memory (well + harness MCP) ───────────────────────────────────────────
# engram is Völundr's engine only (the Allfather, 2026-11-10). A harness reaches memory
# through the WELL DOOR — this body's gateway, `/mcp/well` — never a direct
# `engram-mcp --db` stdio server, which writes the seat's own file and never reaches
# the heart. So the health metric is the door, and a direct engram is a LEAK: the
# step seats every harness from pi's one set (bin/bridge/mcp-config.sh seat — a named
# merge, backups kept) and reports any engram it still finds.
step_memory() {
  role_gate memory heart,dev "the well (the record's store · a body's door)" || return 0
  # The well is ONE memory and it lives in the hoard — always.
  if [ -n "${ENGRAM_DB:-}" ]; then
    local db="$ENGRAM_DB"
  else
    . "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null || true
    hoard_memory_store db
  fi
  local door=0 leak=0 f
  [ "$CHECK" = 0 ] && "$SCRIPT_DIR/../bridge/mimir-bridge.sh" --start >/dev/null 2>&1 || true
  if [ "$CHECK" = 0 ] && [ -x "$SCRIPT_DIR/../bridge/mcp-config.sh" ]; then
    "$SCRIPT_DIR/../bridge/mcp-config.sh" seat >/dev/null 2>&1 \
      || add memory-door WARN "a harness could not be seated — run bin/bridge/mcp-config.sh seat --check"
  fi
  for f in "$ROOT/opencode.json" "$HOME/.config/opencode/opencode.json" "$HOME/.pi/agent/mcp.json" "$HOME/.pi/agent/mcp-adapter.json" "$HOME/.claude.json" "$HOME/.cursor/mcp.json" "$HOME/.codex/config.toml" "$HOME/.hermes/config.yaml"; do
    [ -f "$f" ] || continue
    grep -q '/mcp/well' "$f" 2>/dev/null && door=$((door+1))
  done
  # A leak is read from the seating door itself (it parses each format), never by a
  # grep that would also match a tool name or a line of history in a harness's file.
  if [ -x "$SCRIPT_DIR/../bridge/mcp-config.sh" ]; then
    leak="$("$SCRIPT_DIR/../bridge/mcp-config.sh" seat --check 2>/dev/null | grep -c 'direct engram' || true)"
    leak="${leak:-0}"
  fi
  local store="absent"; [ -f "$db" ] && store="present"
  if [ "$leak" -gt 0 ]; then
    add memory WARN "engram store $store · well door in $door harness configs · DIRECT engram in $leak — run bin/bridge/mcp-config.sh seat"
  else
    add memory OK "engram store $store · well door in $door harness configs · no direct engram"
  fi
}

# ── 5a2. the record — the heart's offices (plan 51 P1) ───────────────────────
# The record — the home, the engram store, the Runes ledger, the plans and the
# journal FOLD — lives on ONE machine: the heart. The fold receiver and the
# record crons are the heart's to run; a body that ran them would fork the chain
# (Law 7). So this step exists only where the heart does, and a body reports the
# SKIP with its reason — never a substituted install.
step_record() {
  role_gate record heart "the record (fold · store · record crons) lives on the heart" || return 0
  local db="" store="absent" fold="absent" crons="0" cronf=""
  command -v hoard_memory_store >/dev/null 2>&1 && hoard_memory_store db
  [ -n "$db" ] && [ -f "$db" ] && store="present"
  [ -x "$SCRIPT_DIR/../records/journal-receive.sh" ] && fold="present"
  command -v hoard_settings_dir >/dev/null 2>&1 && hoard_settings_dir cronf
  [ -n "$cronf" ] && [ -f "$cronf/cron.yaml" ] || cronf="$ROOT/.agents/config"
  [ -f "$cronf/cron.yaml" ] && crons="$(grep -c '@heart' "$cronf/cron.yaml" 2>/dev/null || printf 0)"
  if [ "$CHECK" = 1 ]; then
    add record OK "would hold the record — engram store $store · journal fold $fold · $crons record cron(s)"
    return
  fi
  if [ "$store" != present ] || [ "$fold" != present ]; then
    add record WARN "the record is incomplete — engram store $store, journal fold $fold (bin/bridge/mimir-bridge.sh --start)"
    return
  fi
  add record OK "holds the record — engram store $store · journal fold $fold · $crons record cron(s)"
}

# ── 5b. smidja db (visualizer readiness) ─────────────────────────────
# The smithy's install DEPENDS on uv (2026-12-10, the judge's item 2): its `install.sh --check` refuses without uv, and
# every chain is a `uv run` script. step_prereqs provisions uv, but `--check` skips provisioning and a seat can reach
# this step before the PATH it wrote is adopted — so the dependency is stated here, once, instead of assumed.
ensure_uv_for_smidja() {
  have uv && return 0
  [ -x "$SCRIPT_DIR/prereq-ensure.sh" ] || return 1
  "$SCRIPT_DIR/prereq-ensure.sh" uv >/dev/null 2>&1 || true
  [ -x "$HOME/.local/bin/uv" ] && export PATH="$HOME/.local/bin:$PATH"
  have uv
}

step_smidja() {
  # THE SMITHY ITSELF, ON EVERY SEAT (plan 314): the factory engine behind `eindri-start.sh --factory`. It installs
  # into its own app home through the one apps door; Gróa's nightly Nornir row keeps it current afterwards.
  if [ "${YMIR_SMIDJA_INSTALL:-1}" = 0 ]; then
    add smidja-engine SKIP "YMIR_SMIDJA_INSTALL=0"
  elif [ ! -x "$ROOT/bin/apps/apps.sh" ]; then
    add smidja-engine SKIP "no bin/apps/apps.sh in this tree"
  elif "$ROOT/bin/apps/apps.sh" check smidja >/dev/null 2>&1; then
    add smidja-engine OK "installed in its own home (bin/apps/apps.sh check smidja)"
  elif [ "$CHECK" = 1 ]; then
    add smidja-engine WARN "not installed or red — a full run installs it (bin/apps/apps.sh install smidja)"
  elif ! ensure_uv_for_smidja; then
    add smidja-engine WARN "uv is not installed and could not be fetched — the chains are uv scripts (bin/engine/prereq-ensure.sh uv)"
  elif "$ROOT/bin/apps/apps.sh" install smidja >/dev/null 2>&1; then
    add smidja-engine OK "installed in its own home — smidja doctor says what it still needs"
  else
    add smidja-engine WARN "the install did not finish (it needs git, uv and bun) — run bin/apps/apps.sh install smidja"
  fi
  role_gate smidja heart,dev "the smithy" || return 0
  if [ -x "$SCRIPT_DIR/../desktop/smidja-bootstrap.sh" ]; then
    if [ "$CHECK" = 1 ]; then
      local dbok vizok
      [ -f "$YMIR_HOME/smidja/smidja.db" ] && dbok=present || dbok=missing
      [ -n "${SMIDJA_VIZ:-}" ] && [ -d "$SMIDJA_VIZ/dist" ] && vizok=built || vizok=unbuilt
      if [ "$dbok" = missing ]; then
        add smidja WARN "smidja.db missing — a full run (without --check) creates it and seeds one bootstrap session"
      else
        add smidja OK "smidja.db $dbok · visualizer UI $vizok"
      fi
    elif ! have uv; then
      # The bootstrap creates the schema through the tracer, run under uv so the
      # smidja deps resolve without a system install.
      add smidja WARN "needs uv — bin/engine/prereq-ensure.sh uv (the visualizer stays empty without it)"
    else
      if "$SCRIPT_DIR/../desktop/smidja-bootstrap.sh" >/dev/null 2>&1; then add smidja OK "smidja.db ready (visualizer has data)"; else add smidja WARN "could not bootstrap smidja.db — run bin/desktop/smidja-bootstrap.sh to see why"; fi
    fi
  else add smidja SKIP "no smidja-bootstrap.sh"; fi
  # The smithy's two doors (2026-11-19, the Allfather: "they need to be connected to the
  # mcp so i can run the smidja from them"): `smidja` on PATH, and the Smíðja MCP in pi's
  # one set, carried into Claude Code, Codex, OpenCode, Cursor and Hermes by the house's
  # seating door. Seated from the PIN — a door that names a working tree dies with it.
  local doors_factory="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}/apps/smidja-factory"
  [ -x "$doors_factory/scripts/install-doors.py" ] || smidja_factory_dir doors_factory 2>/dev/null || doors_factory=""
  if [ -n "$doors_factory" ] && [ -x "$doors_factory/scripts/install-doors.py" ]; then
    if [ "$CHECK" = 1 ]; then
      if "$doors_factory/scripts/install-doors.py" --check --no-harnesses >/dev/null 2>&1; then
        add smidja-doors OK "smidja on PATH · the Smíðja MCP in pi's set"
      else
        add smidja-doors WARN "the smithy's doors are not seated — run $doors_factory/scripts/install-doors.py"
      fi
    elif "$doors_factory/scripts/install-doors.py" >/dev/null 2>&1; then
      add smidja-doors OK "smidja on PATH · the Smíðja MCP seated in every harness"
    else
      add smidja-doors WARN "a door was not seated — run $doors_factory/scripts/install-doors.py to see which"
    fi
  else
    add smidja-doors SKIP "no install-doors.py in the smithy on this machine"
  fi
  # The visualizer API serves its UI from ./dist — without a build it answers
  # the API but shows "No ./dist build found". Build it once when absent.
  local viz="${SMIDJA_VIZ:-}"; [ -n "$viz" ] || return 0
  [ -d "$viz" ] || return 0
  if [ -d "$viz/dist" ]; then
    add visualizer OK "UI built (served on :8437)"
  elif [ "$CHECK" = 1 ]; then
    add visualizer WARN "UI not built (run without --check)"
  elif command -v bun >/dev/null 2>&1; then
    if [ ! -d "$viz/node_modules" ] && ! (cd "$viz" && bun install >/dev/null 2>&1); then
      add visualizer WARN "bun install failed — (cd $viz && bun install)"
    elif (cd "$viz" && bun run build >/dev/null 2>&1); then
      add visualizer OK "UI built (served on :8437)"
    else
      add visualizer WARN "UI build failed — (cd $viz && bun run build)"
    fi
  else
    add visualizer WARN "no bun — cannot build the visualizer UI"
  fi
}

# ── 5c. the SPA ──────────────────────────────────────────────────────────────
# Hlidskjalf installs with npm (its own lockfile), not bun, and its API serves the
# UI from ./dist. Without this step a fresh clone has no SPA and no build.
step_spa() {
  role_gate hlidskjalf heart,dev "the control plane (Hlidskjalf)" || return 0
  local app; app_dir hlidskjalf app || app=""
  local app_ok="$app"
  [ -d "$app" ] || { add hlidskjalf SKIP "no apps/hlidskjalf"; return 0; }
  if [ "$CHECK" = 0 ]; then
    if ! have npm; then
      add hlidskjalf WARN "no npm — cannot install the SPA"; return 0
    fi
    local install_cmd
    if [ ! -d "$app/node_modules" ]; then
      # `npm ci` when a lockfile is present: it installs EXACTLY what is recorded and never
      # rewrites package-lock.json. `npm install` on a checkout edits a tracked file, so the
      # tree is left dirty and the next `git pull --ff-only` refuses — measured on a Windows
      # seat 2026-11-03, where the documented bootstrapper pulls after every install.
      if [ -f "$app/package-lock.json" ]; then
        install_cmd="npm ci --no-audit --no-fund"
      else
        install_cmd="npm install --no-audit --no-fund"
      fi
      if ! (cd "$app" && $install_cmd >/dev/null 2>&1); then
        add hlidskjalf WARN "$install_cmd failed — (cd $app && $install_cmd)"; return 0
      fi
    fi
    if [ ! -d "$app/dist" ] && ! (cd "$app" && npm run build >/dev/null 2>&1); then
      add hlidskjalf WARN "installed, build failed — (cd $app && npm run build)"; return 0
    fi
  fi
  if [ ! -d "$app/node_modules" ] || [ ! -d "$app/dist" ]; then
    add hlidskjalf WARN "not installed (run without --check)"; return 0
  fi
  # Electron's runtime comes from a gated postinstall. package.json pins the
  # approval, but verify the binary so the desktop shell never fails silently.
  # The answer comes from the resolver (P1): app-local, workspace-hoisted, or
  # the sibling package — never one hardcoded path.
  if [ "$(electron_runtime_state "$app" "$ROOT" "$(app_pkg hlidskjalf)" 2>/dev/null || echo absent)" = ok ]; then
    add hlidskjalf OK "installed + built + electron (served on :3888)"
  elif [ "$CHECK" = 1 ]; then
    add hlidskjalf WARN "installed + built, but electron has no binary — run: bin/desktop/electron-ensure.sh ensure"
  else
    # A gated postinstall is the normal case on npm 11+, so the install MENDS it
    # here rather than telling the user to do it by hand (the Allfather, 2026-11-08:
    # "electron are missing errors"). One door, four callers.
    if [ -x "$ROOT/bin/desktop/electron-ensure.sh" ] && \
       "$ROOT/bin/desktop/electron-ensure.sh" ensure --root "$ROOT" --quiet >/dev/null 2>&1; then
      add hlidskjalf OK "installed + built + electron (mended from a gated postinstall)"
    else
      add hlidskjalf WARN "installed + built, but electron has no binary — run: bin/desktop/electron-ensure.sh ensure"
    fi
  fi
}

# ── 5i. the council of models ────────────────────────────────────────────────
# Plan 92. The extension ships in `.pi/extensions/logretta/`, but a council with no
# stack is a loud skip — and plan 66 §7 is the law here: a feature is not done when its
# code exists, it is done when the install seats it. The ensure door seeds the roster
# from the template ONLY when the home has none; an existing stack is the operator's
# models and is never overwritten.
step_council() {
  local ens="$SCRIPT_DIR/../pi/logretta-ensure.sh"
  [ -x "$ens" ] || { add council SKIP "no logretta-ensure.sh"; return; }
  if [ "$CHECK" = 1 ]; then
    add council OK "would seat the council's roster (<home>/config/logretta-stack.yaml) if absent"
    return
  fi
  if out="$("$ens" ensure 2>&1)"; then
    if printf '%s' "$out" | grep -q '"seeded"'; then
      add council OK "roster seeded — name YOUR models: logretta_stack"
    else
      add council OK "roster already seated"
    fi
  else
    add council WARN "the council's roster is invalid — run bin/pi/logretta-ensure.sh status"
  fi
}

# ── 6. loaders ───────────────────────────────────────────────────────────────
step_loaders() {
  if [ -x "$SCRIPT_DIR/../seat/valknut-load.sh" ]; then
    if [ "$CHECK" = 1 ]; then
      add loaders OK "valknut-load.sh present"
      # The harness extensions and hook wiring are checked, never written, in --check mode.
      if [ -x "$SCRIPT_DIR/../seat/harness-extensions-install.sh" ]; then
        if "$SCRIPT_DIR/../seat/harness-extensions-install.sh" --check >/dev/null 2>&1; then
          add harness-extensions OK "every harness present carries the house's extensions and the three Claude hooks"
        else
          add harness-extensions WARN "a harness differs — run bin/seat/harness-extensions-install.sh --check"
        fi
      fi
      # The two faults of 2026-11-10 are NOT healed by --check: they are NAMED here and
      # mended by migration 0019 on a real install/update. A check that repaired the
      # tree would hide exactly the state it exists to report.
      if [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ]; then
        if out="$("$SCRIPT_DIR/../seat/seat-reap.sh" --verify 2>&1)"; then
          add seats OK "seat-reap wired; no worktree reports an extension deletion; no worktree recorded as a root"
        else
          add seats WARN "$(printf '%s' "$out" | sed -n 's/^seat-reap: //p' | head -1) — a real install/update heals it (migration 0019)"
        fi
      fi
    else
      # Rule: a seat that cannot be seated is not installed. This warned and
      # carried on, which is how a capability exists in the repo and is silently
      # absent on the machine (plan 66 §7).
      # --all: every harness, on every platform (Pi · OpenCode · Hermes — each skips cleanly
      # when it is not installed). RULES/05: the core does it once; the Windows door hands the
      # install to this same script inside WSL, and macOS runs it directly.
      if "$SCRIPT_DIR/../seat/valknut-load.sh" --all >/dev/null 2>&1; then
        add loaders OK "agents/skills/extensions loaded"
      else
        add loaders FAIL "the seat could not be seated — run bin/seat/valknut-load.sh --status"
      fi

      # The harness EXTENSIONS and HOOK WIRING (RULES/13, and the Allfather's law 2026-11-10):
      # every harness present gets the house's hook scripts, and Claude gets three USER-scope
      # hooks — the AGENTS.md loader, the Eindri-only PreToolUse, and the global Gná arm. They
      # are installed here, mended by Gróa's update, and checked by Eir; a harness that is
      # absent is a clean skip (RULES/25).
      if [ -x "$SCRIPT_DIR/../seat/harness-extensions-install.sh" ]; then
        if "$SCRIPT_DIR/../seat/harness-extensions-install.sh" >/dev/null 2>&1; then
          add harness-extensions OK "every harness present carries the house's extensions and hook wiring"
        else
          add harness-extensions WARN "a harness differs — run bin/seat/harness-extensions-install.sh and read its rows"
        fi
      fi

      # The Gná arm's SESSION SIDE, per harness (plan 177 H4). A harness with a hook surface is
      # armed here, not left to the operator's memory; a harness without one is named as incapable
      # by the door itself. No Hermes on this host is a clean skip (RULES/25).
      if [ -x "$SCRIPT_DIR/../pi/arm.sh" ]; then
        if ! command -v hermes >/dev/null 2>&1; then
          add arm SKIP "no Hermes on this host — no session hook to seat"
        elif "$SCRIPT_DIR/../pi/arm.sh" hook hermes --install >/dev/null 2>&1; then
          add arm OK "Hermes session hook seated (digest at session start, delivered on the first turn)"
        else
          add arm WARN "Hermes session hook not seated — run bin/pi/arm.sh hook hermes --install"
        fi
      fi

      # The phone gateway (plan 68 P1). Installed and UPDATED, not just written: a capability
      # that is committed and never seated is the exact failure this file already fails on
      # (see the Rule comment above), so the gateway gets the same treatment as the extensions —
      # its adopted dependency is installed, and it is PROVEN by its own smoke test before this
      # install is allowed to call itself done.
      if [ "$CHECK" = 1 ]; then
        add gateway OK "ymir-gateway present (tools/ymir-gateway)"
      else
        ( cd "$SCRIPT_DIR/tools/ymir-gateway" 2>/dev/null \
            && npm i --no-audit --no-fund @agentclientprotocol/sdk >/dev/null 2>&1 ) || true
        if bash "$SCRIPT_DIR/tools/ymir-gateway/smoke.sh" >/dev/null 2>&1; then
          add gateway OK "ymir-gateway seated and its smoke test answers"
        else
          add gateway FAIL "ymir-gateway smoke test failed — run bash tools/ymir-gateway/smoke.sh"
        fi
      fi
      # Seat the post-merge rebind hook as well. Pi loads its extensions from
      # ${HOME}/.pi/agent/extensions/, so a merged extension fix stays invisible
      # to the running harness unless the bind re-runs. No install and no update
      # should leave the surfaces stale.
      "$SCRIPT_DIR/../seat/valknut-load.sh" --install >/dev/null 2>&1 \
        && add loaders OK "post-merge rebind hook seated" \
        || add loaders WARN "post-merge hook not seated"
    fi
  else add loaders SKIP "no valknut-load.sh"; fi
}

# ── opencode V2 plugin: Ymir tools as first-class OpenCode tools & commands (Plan 109)
step_opencode_v2_plugin() {
  # Tier 0, not a dev privilege: the harness integration is what makes Ymir exist for an OpenCode user
  # (RULES/25, 2026-11-02 — the tiers). Gate on the harness being installed, never on a fleet role.
  have opencode || { add opencode-v2-plugin SKIP "no opencode on this host — nothing to integrate with"; return 0; }
  local plugin_dir="$ROOT/.opencode/plugins"
  local target_dir="${HOME}/.config/opencode/plugins"
  local tool_file="ymir-tools.ts"
  local pkg_file="package.json"
  
  if [ ! -f "$plugin_dir/$tool_file" ] || [ ! -f "$plugin_dir/$pkg_file" ]; then
    add opencode-v2-plugin SKIP "source plugin not found in $plugin_dir"
    return
  fi
  
  if [ "$CHECK" = 1 ]; then
    if [ -f "$target_dir/$tool_file" ] && [ -f "$target_dir/$pkg_file" ]; then
      # Verify they're identical
      if diff -q "$plugin_dir/$tool_file" "$target_dir/$tool_file" >/dev/null 2>&1 && \
         diff -q "$plugin_dir/$pkg_file" "$target_dir/$pkg_file" >/dev/null 2>&1; then
        add opencode-v2-plugin OK "V2 plugin deployed and current"
      else
        add opencode-v2-plugin WARN "V2 plugin deployed but stale (run without --check to update)"
      fi
    else
      add opencode-v2-plugin WARN "V2 plugin not deployed (run without --check to deploy)"
    fi
    return
  fi
  
  # Deploy to global plugin directory
  mkdir -p "$target_dir"
  cp "$plugin_dir/$tool_file" "$target_dir/"
  cp "$plugin_dir/$pkg_file" "$target_dir/"
  
  # Verify deployment
  if [ -f "$target_dir/$tool_file" ] && [ -f "$target_dir/$pkg_file" ]; then
    add opencode-v2-plugin OK "V2 plugin deployed to ~/.config/opencode/plugins/"
  else
    add opencode-v2-plugin FAIL "could not deploy V2 plugin"
  fi
}

# ── Codex plugin: the same Ymir doors, served through stdio MCP ──────────────
step_codex_plugin() {
  have codex || { add codex-plugin SKIP "no codex on this host — nothing to integrate with"; return 0; }
  have node || { add codex-plugin FAIL "node is required for the Codex plugin"; return 0; }
  local door="$SCRIPT_DIR/../seat/codex-plugin-install.mjs" output
  [ -f "$door" ] || { add codex-plugin FAIL "the Codex plugin installer is missing from this package"; return 0; }
  local args=(); [ "$CHECK" = 1 ] && args+=(--check)
  if output="$(node "$door" "${args[@]}" 2>&1)"; then
    add codex-plugin OK "$output"
  else
    add codex-plugin FAIL "$output"
  fi
}

# ── 6b. delivery gates (git hooks) ───────────────────────────────────────────
#
# Rule 08: work leaves by PR, and every push carries a fix note. The
# guards live in bin/ (branch-guard, fixes-guard, secret-guard) but git
# only reads .git/hooks, so the install seats them there — the gate is live
# from the first commit of a fresh clone. Idempotent: each --install rewrites
# its own hook.
# ── 6a. the vault — Hnitbjörg, the encrypted document stronghold ─────────────
# A LUKS2 container, sealed by default, opened only with sudo and the operator's
# passphrase. This step ensures cryptsetup and the vault directory; it NEVER
# creates a vault — init asks for a passphrase only the operator may type.
step_vault() {
  local ens="$SCRIPT_DIR/../vault/hnitbjorg-ensure.sh"
  [ -x "$ens" ] || { add vault SKIP "no hnitbjorg-ensure.sh"; return; }
  if [ "$CHECK" = 1 ]; then
    add vault OK "would ensure cryptsetup + the vault path (init offered, never automatic)"
    return
  fi
  if "$ens" ensure --install >/dev/null 2>&1; then
    . "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null || true
    local home="" img="" state="absent"
    command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root home
    if [ -n "$home" ]; then
      img="${YMIR_VAULT_DIR:-$home/vault}/hnitbjorg.img"
      [ -e "$img" ] && state="sealed"
    fi
    add vault OK "cryptsetup present · vault $state (init: bin/vault/hnitbjorg.sh init)"
  else
    add vault WARN "cryptsetup absent — bin/vault/hnitbjorg-ensure.sh ensure --install"
  fi
}

step_room() {
  # Gladsheim — the fleet room (plan 73/75). ROLE-AWARE by construction: the engine runs
  # ONCE per operator install — here on a lone box, on the HEART in a fleet — and every
  # other seat is a client that skips cleanly. gladsheim-ensure.sh asks the ONE shape
  # resolver (bin/fleet/topology.sh) rather than re-deriving it (plan 76).
  local ens="$SCRIPT_DIR/../room/gladsheim-ensure.sh"
  [ -x "$ens" ] || { add room SKIP "no gladsheim-ensure.sh"; return; }
  if [ "$CHECK" = 1 ]; then
    add room OK "would seat the room's role for this machine's shape (engine on the heart; client on a seat)"
    return
  fi
  if "$ens" ensure >/dev/null 2>&1; then
    local role="engine"; "$ens" status 2>/dev/null | grep -q '"holds_engine","no"' && role="client"
    add room OK "the room's role is seated ($role) · bin/room/gladsheim.sh send|read"
  else
    add room WARN "could not seat the room — bin/room/gladsheim-ensure.sh ensure"
  fi
}

step_gates() {
  # The hooks directory GIT consults, not a guessed `.git/hooks`: the install seats
  # `core.hooksPath .githooks` (2026-11-20), so this check must ask git or it would report the
  # shipped hooks as absent on every machine that has them.
  local hooks pre_commit pre_push
  hooks="$(git -C "$ROOT" rev-parse --git-path hooks 2>/dev/null)" || hooks=""
  [ -n "$hooks" ] || { add gates SKIP "not a git checkout"; return; }
  case "$hooks" in /*) ;; *) hooks="$ROOT/$hooks" ;; esac
  pre_commit="$hooks/pre-commit"; pre_push="$hooks/pre-push"
  if [ ! -d "$hooks" ]; then add gates SKIP "not a git checkout"; return; fi
  if [ "$CHECK" = 1 ]; then
    if [ -x "$SCRIPT_DIR/../gates/seat-woven-driver.sh" ] && "$SCRIPT_DIR/../gates/seat-woven-driver.sh" --check >/dev/null 2>&1; then
      add woven-driver OK "the reweave driver is seated"
    else
      add woven-driver WARN "the merge=regenerate driver is not seated — bash bin/gates/seat-woven-driver.sh"
    fi
    if [ -x "$pre_commit" ] && [ -x "$pre_push" ]; then
      add gates OK "pre-commit + pre-push installed"
    else
      add gates WARN "hooks not installed — bin/gates/guards/secret-guard.sh --install && bin/gates/guards/fixes-guard.sh --install"
    fi
    # The home repo is where the private data lives, so its ward matters more
    # than this repo's four. Report it separately so a dormant vault is visible.
    local hh; hh="${YMIR_HOME}/.git/hooks/pre-commit"
    if [ -x "$hh" ]; then add hoard-gate OK "home pre-commit seated";
    else add hoard-gate WARN "home hooks not installed — bin/gates/guards/hoard-guard.sh --install"; fi
    return
  fi
  [ -x "$SCRIPT_DIR/../gates/guards/secret-guard.sh" ] && "$SCRIPT_DIR/../gates/guards/secret-guard.sh" --install >/dev/null 2>&1 || true
  [ -x "$SCRIPT_DIR/../gates/guards/fixes-guard.sh" ] && "$SCRIPT_DIR/../gates/guards/fixes-guard.sh" --install >/dev/null 2>&1 || true
  # Seat the ward on the PRIVATE home too — every install layer, every machine.
  [ -x "$SCRIPT_DIR/../gates/guards/hoard-guard.sh" ] && "$SCRIPT_DIR/../gates/guards/hoard-guard.sh" --install >/dev/null 2>&1 || true
  # Seat the WOVEN-DOCUMENT merge driver (plan 211). `.gitattributes` has promised
  # `merge=regenerate` since plan 174; measured 2026-11-06, the promise pointed at a worktree
  # that no longer existed, so every generated register collided on every branch.
  [ -x "$SCRIPT_DIR/../gates/seat-woven-driver.sh" ] && "$SCRIPT_DIR/../gates/seat-woven-driver.sh" >/dev/null 2>&1 || true
  if [ -x "$pre_commit" ] && [ -x "$pre_push" ]; then add gates OK "pre-commit + pre-push installed"
  else add gates WARN "could not write .git/hooks — gates are dormant"; fi
  local hh; hh="${YMIR_HOME}/.git/hooks/pre-commit"
  if [ -x "$hh" ]; then add hoard-gate OK "home pre-commit seated";
  else add hoard-gate WARN "home hooks not seated — bin/gates/guards/hoard-guard.sh --install"; fi
}

# ── 6c. desktop marks (the rune, the entry, the contract) ────────────────────
#
# Every app wears its OWN rune in the operator's desktop: the icon into the icon
# theme, the .desktop entry into their applications dir (so every app is
# dockable and pinnable), and the Ymir contract deployed into pi's agent home so
# every session - in ANY folder - loads Brokk. Idempotent, and it writes to the
# operator's real data dir, never a sandbox one.
step_marks() {
  role_gate marks dev "the dev desktop layer" || return 0
  if [ ! -x "$SCRIPT_DIR/../desktop/design-icon.sh" ]; then add marks SKIP "no design-icon.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    # A check reports what is TRUE, not what reassures: count the entries really on
    # disk, and name the halls that are not.
    local cw=(hlidskjalf odrerir sessrumnir smidja) cn=0 cgone=""
    for v in "${cw[@]}"; do
      if [ -f "$HOME/.local/share/applications/ymir-$v.desktop" ]; then cn=$((cn+1)); else cgone="$cgone $v"; fi
    done
    if [ "$cn" -eq "${#cw[@]}" ]; then
      add marks OK "${cn} desktop app marks installed"
    else
      add marks WARN "${cn}/${#cw[@]} desktop app marks - missing:$cgone (run without --check to write them)"
    fi
    return
  fi
  # The apps' own launcher templates land first (the freedesktop half of desktop
  # integration, for ANY Linux desktop), and the rune marks are minted and
  # installed over them — so the themed rune name wins for the surfaces that have
  # one, instead of a template's absolute .png.
  if [ -x "$SCRIPT_DIR/../desktop/desktop-place.sh" ]; then
    "$SCRIPT_DIR/../desktop/desktop-place.sh" entries >/dev/null 2>&1 || true
  fi
  # The icon SOURCES are tracked files. Minting rewrites them, which leaves the checkout dirty
  # and makes the next `git pull --ff-only` refuse (measured 2026-11-03 on Windows/WSL2). So a
  # fresh clone mints what is missing, and a tree that already carries its runes is left alone.
  if [ -x "$SCRIPT_DIR/../desktop/design-icon.sh" ]; then
    local need_mint=0
    for v in hlidskjalf odrerir sessrumnir smidja-factory; do
      [ -f "$ROOT/apps/$v/public/icon.svg" ] || need_mint=1
    done
    [ "$need_mint" = 1 ] && "$SCRIPT_DIR/../desktop/design-icon.sh" mint --all >/dev/null 2>&1 || true
    "$SCRIPT_DIR/../desktop/design-icon.sh" install >/dev/null 2>&1 || true
  fi
    [ -r "$HOME/.pi/agent/AGENTS.md" ] || [ -d "$HOME/.pi/agent" ] && {
      ln -sfn "$ROOT/AGENTS.md" "$HOME/.pi/agent/AGENTS.md" 2>/dev/null || true
    }
    # VERIFY, never claim. This step once reported four marks while Smidja's entry had
    # never been written: it counted what design-icon.sh PRINTED, not what landed. A
    # mark is present when its file is on disk, executable, with an Exec that resolves
    # and an Icon the theme carries.
    local want=(hlidskjalf odrerir sessrumnir smidja) missing=0 weak=0 gone=""
    for v in "${want[@]}"; do
      f="$HOME/.local/share/applications/ymir-$v.desktop"
      if [ ! -f "$f" ]; then missing=$((missing+1)); gone="$gone $v"; continue; fi
      [ -x "$f" ] || chmod +x "$f" 2>/dev/null || true
      exe="$(sed -n 's/^Exec=//p' "$f" | head -1 | awk '{print $1}')"
      ico="$(sed -n 's/^Icon=//p' "$f" | head -1)"
      { [ -n "$exe" ] && [ -x "$exe" ]; } || weak=$((weak+1))
      [ -f "$HOME/.local/share/icons/hicolor/scalable/apps/$ico.svg" ] || weak=$((weak+1))
    done
    local total=${#want[@]}
    if [ "$missing" -gt 0 ]; then
      add marks WARN "$((total-missing))/$total marks - MISSING:$gone (checked the files, not a log line)"
    elif [ "$weak" -gt 0 ]; then
      add marks WARN "$total marks present but $weak do not resolve (Exec or Icon)"
    else
      add marks OK "$total marks verified - entry + glyph + resolvable Exec, each hall"
    fi
}

# ── 7. services ──────────────────────────────────────────────────────────────
step_services() {
  role_gate services heart,dev "the role's web stack" || return 0
  [ "$SKIP_SERVICES" = 1 ] && { add services SKIP "--skip-services"; return; }
  if [ "$CHECK" = 1 ]; then
    local up=0
    for p in 3888 3889 4602 4603; do (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null && up=$((up+1)); done
    add services OK "$up/4 ports up (3888/3889/4602/4603)"; return
  fi
  # The web stack is SEATED as user units on dev seats (hlidskjalf-spa · gate ·
  # mimir · bifrost · smidja, all joined to ymir.target and raised by the fleet
  # step above) — the old "run scripts/start.sh and hope" road is retired. This
  # step PROVES the raise: the boot proof reads systemd directly and exits
  # non-zero when a role-owed program is not enabled. Desktop windows stay on
  # demand; the services are what boot owes.
  if out="$("$SCRIPT_DIR/ymir-autoboot.sh" verify 2>&1)"; then
    add services OK "autoboot verified — every dev-seat service is enabled and standing"
  else
    local nbad; nbad="$(printf '%s' "$out" | grep -cE '"disabled"|"failed"|"inactive"' || true)"
    add services FAIL "boot proof failed ($nbad program(s)) — bin/engine/ymir-autoboot.sh verify names them"
  fi
}

# ── 7b. desktop (both Electron apps) ──────────────────────────
# The operator should SEE the applications when the install finishes, so we
# raise both desktop shells (Hlidskjalf + Smíðja) as separate processes.
step_desktop() {
  role_gate desktop dev "the dev desktop layer" || return 0
  if [ "$NO_DESKTOP" = 1 ]; then add desktop SKIP "--no-desktop"; return; fi
  if [ ! -x "$ROOT/scripts/electron.sh" ]; then add desktop SKIP "no scripts/electron.sh"; return; fi
  if [ "$CHECK" = 1 ]; then
    # A check probes: every surface must RESOLVE an executable runtime and be
    # routed by the right class (bin/desktop/desktop-verify.sh — read-only, few
    # seconds). Fails loudly, naming the surface and the resolved path.
    if [ -x "$ROOT/bin/desktop/desktop-verify.sh" ]; then
      if out="$("$ROOT/bin/desktop/desktop-verify.sh" 2>&1)"; then
        add desktop OK "verified: every surface resolves a runnable Electron and is routed right"
      else
        add desktop FAIL "$(printf '%s' "$out" | grep -m1 'FAIL' | sed 's/^  //')"
      fi
    else
      add desktop OK "would verify + launch the desktop shells"
    fi
    return
  fi
  # A headless host has no display; launching a window would only fail.
  # DISPLAY/WAYLAND_DISPLAY are X11/Wayland variables — macOS has a display and
  # neither of them, so testing only those would wrongly skip every Mac.
  # no display is no reason to skip the shortcuts: a WSL install writes Windows Start-menu shortcuts with no Linux
  # display at all, and a desktop's entries are files (plan 275 S11). Only the live verify below needs a display.
  # P4 (2026-09-24): the INSTALL-TIME guarantee — before any window is claimed,
  # every surface must resolve an executable runtime that ANSWERS --version and
  # is routed by the right class. A runtime that is merely absent is a FAILURE,
  # never the old silent SKIP: the launcher must not proceed into a path that
  # npm will never make.
  if [ -x "$ROOT/bin/desktop/desktop-verify.sh" ]; then
    local vout vrc
    vout="$("$ROOT/bin/desktop/desktop-verify.sh" 2>&1)"
    vrc=$?
    if [ "$vrc" != 0 ]; then
      add desktop FAIL "$(printf '%s' "$vout" | grep -m1 'FAIL' | sed 's/^  //')"
      return 0
    fi
  fi
  # One window per surface that is here: the halls are not one app.
  # plan 275 S11 (2026-11-12): the install writes every app's SHORTCUT on this platform and opens no window. It used
  # to raise four windows on the user's desk as its proof; the proof is the release's headless check
  # (bin/engine/release.sh prove), and a person opens an app from its icon.
  if [ -x "$ROOT/bin/desktop/shortcuts.sh" ]; then
    local sout
    if sout="$("$ROOT/bin/desktop/shortcuts.sh" 2>&1)"; then
      add desktop OK "verified; $(printf '%s' "$sout" | grep -c '"written"') shortcut(s) written ($(printf '%s' "$sout" | sed -n '2p' | tr -d ' "'))"
    else
      add desktop WARN "shortcuts owed — $(printf '%s' "$sout" | grep -m1 OWED | tr -d '"')"
    fi
  else
    add desktop OK "verified (no shortcut writer in this tree)"
  fi
}

# ── 8. register ──────────────────────────────────────────────────────────────
# ── 8b. the way in — RETIRED (plan 275 item 30) ──────────────────────────────
# The halls are LOCAL. There is no in-app login, no invite code and no GitHub
# door to seed: the desktop session is the authority and every app listens on
# loopback only. Hosted, shared surfaces are Gimlé's (plan 284). The steps stay
# in the list, and say so, so an install report still answers "how do I let
# someone in?" with the truth instead of silence.
step_invite() {
  add invite SKIP "not needed: the halls are local (plan 275 item 30) — a shared, invited surface is Gimlé's (plan 284)"
}

step_auth() {
  add auth SKIP "not needed: the halls carry no login (plan 275 item 30) — the desktop session is the authority"
}

step_register() {
  if [ "$CHECK" = 1 ]; then add register OK "would write workspace/INSTALL.md"; return; fi
  local out="$WORKSPACE/INSTALL.md"
  {
    printf '# Ymir — first setup\n\n'
    printf 'Provisioned by `bin/engine/ymir-install.sh` at %s.\n\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '## Workspaces\n\n'; printf -- '- personal\n\n'
    printf '## Engines\n\n- Yggdrasil → treehouse\n- Utgard → sandcastle\n- Mjollnir/Glitnir → no-mistakes\n- Hermes → hermes-agent (worker runtime)\n- Sessrúmnir → pi-desktop (desktop GUI, vendored at apps/sessrumnir)\n\n'
    printf '## Next\n\n1. `gh auth login` (your own GitHub login).\n'
    printf '2. Register your projects and their `git{}` blocks in `hoard/identity/projects.yaml`.\n'
    printf '3. The services rise at boot (role-gated; `bin/engine/ymir-autoboot.sh status` shows them).\n'
    printf '   `scripts/start.sh` remains the manual raise when a window is wanted.\n'
    printf '4. The halls are local (plan 275 item 30): there is no login to share and no\n'
    printf '   invite to mint. A shared, invited surface is GIMLE (plan 284), not a hall.\n'
  } >"$out"
  add register OK "wrote workspace/INSTALL.md"
}

# ── 9. validate ───────────────────────────────────
# Prove the installation actually works: live ports, readable stores, running
# processes. The installer says what it did; this observes the result.
step_validate() {
  # The final gate proves the BOOT as well as the running system: ymir-validate
  # checks live ports/stores; the autoboot proof checks that every role-owed
  # program would RISE at boot (enabled + standing). Both must pass for the
  # install to claim "it stands".
  if [ ! -x "$SCRIPT_DIR/ymir-validate.sh" ] || [ ! -x "$SCRIPT_DIR/ymir-autoboot.sh" ]; then
    add validate SKIP "no ymir-validate.sh / ymir-autoboot.sh"; return
  fi
  if [ "$CHECK" = 1 ]; then add validate OK "would verify the running system and the boot proof"; return; fi
  local boot_ok=1 live_ok=0 out nf
  if "$SCRIPT_DIR/ymir-autoboot.sh" verify --quiet >/dev/null 2>&1; then boot_ok=0; fi
  if out="$("$SCRIPT_DIR/ymir-validate.sh" --quiet 2>&1)"; then live_ok=1; else nf="$(printf '%s' "$out" | grep -oE '[0-9]+ required check\(s\) failed' | head -1)"; fi
  if [ "$boot_ok" = 0 ] && [ "$live_ok" = 1 ]; then
    add validate OK "all checks pass — the roll is verified (bin/engine/ymir-autoboot.sh verify)"
  else
    local why=""
    [ "$boot_ok" = 1 ] && why="boot proof failed — bin/engine/ymir-autoboot.sh verify"
    [ -n "$why" ] && [ "$live_ok" = 0 ] && why="$why; "
    [ "$live_ok" = 0 ] && why="${why}${nf:-some live checks} failed — bin/engine/ymir-validate.sh"
    add validate WARN "$why"
  fi
}

# ── 0. herdr panes (visible when inside herdr) ──────────────
# When the Allfather sits within herdr, the install should be SEEN: a pane is
# raised for the run and the steps are executed within it. Outside herdr this is
# a clean fall-through — the same steps, no panes. Nothing here can lose work:
# if a pane cannot be made, the caller runs its command inline.
step_panes() {
  local runner="$SCRIPT_DIR/../seat/herdr-run.sh"
  if [ ! -x "$runner" ]; then add panes SKIP "no herdr-run.sh"; return; fi
  if ! "$runner" available >/dev/null 2>&1; then
    add panes SKIP "no herdr session — steps run inline"
    return
  fi
  if [ "$CHECK" = 1 ]; then
    add panes OK "herdr present — steps would run in visible panes"
    return
  fi
  # Keep the panes the run makes, so the Allfather can read them afterwards.
  YMIR_HERDR_KEEP=1 "$runner" run "install" -- bash -c \
    'echo "Ymir first setup begins $(date -u +%H:%M:%SZ)"; echo "the steps follow in this pane"; echo "repo: $PWD"' \
    >/dev/null 2>&1 && add panes OK "run shown in a herdr pane" || add panes WARN "could not raise a herdr pane"
}

# Ask before touching the machine; --check only previews and never asks.
[ "$CHECK" = 0 ] && confirm_install

# Resolve what this machine IS — BEFORE any step runs, because the role picks the
# component set the whole chain installs (plan 51 P1). This asks when nothing is
# declared and a person is present; otherwise it takes the documented safe body.
establish_roles
[ "$CHECK" = 0 ] && style_patience "the halls are being stood up for the first time"

# ── progress ─────────────────────────────────────────────────────────────────
# The install takes minutes; a user must SEE work rather than silence. Each step
# announces itself before it runs and reports its elapsed time after, so a slow step
# reads as work and a hung one is obvious. Progress goes to stderr: the TOON report
# on stdout stays clean for anything that parses it.
# The step count is the number of `^run_step ` calls below — counted from THIS file so
# adding a step cannot silently drift the [N/M] counter (it read 29/27 after the last
# three steps were added, and the spoken count once said 19). Falls back to a literal
# when the script cannot read itself (e.g. piped from curl | bash).
# The hound: auditd senses + two units. It needs root for the system unit and the
# audit rules, so a machine without passwordless sudo reports a clean skip rather
# than pretending. Its settings are the operator's, in the hoard.
step_garmr() {
  local door="$ROOT/bin/ward/garmr.sh"
  [ -x "$door" ] || { add garmr SKIP "bin/ward/garmr.sh is absent"; return 0; }
  # the nightly renewal runs unattended and never asks for root (plan 350 C): the step is skipped and
  # named without even probing sudo, so the journal carries no "a password is required" line either
  if [ "${YMIR_NO_SUDO:-0}" = 1 ]; then
    add garmr SKIP "needs root, and this run may not ask for it (YMIR_NO_SUDO=1) — run: bin/ward/garmr.sh install"
    return 0
  fi
  if sudo -n true 2>/dev/null; then
    bash "$door" install >/dev/null 2>&1 && add garmr OK "senses armed, hound and brain seated" \
      || add garmr WARN "install failed — run bin/ward/garmr.sh install by hand"
  else
    add garmr SKIP "needs one sudo — run: bin/ward/garmr.sh install"
  fi
}

STEP_TOTAL="$(grep -c '^run_step ' "${BASH_SOURCE[0]}" 2>/dev/null || true)"
case "$STEP_TOTAL" in ''|0|*[!0-9]*) STEP_TOTAL=29 ;; esac
STEP_N=0
run_step() {  # <runner-function> <label spoken to the user>
  STEP_N=$((STEP_N + 1))
  local t0=$SECONDS
  if [ -t 2 ]; then
    # A terminal: rewrite one line in place, so the list stays short and alive.
    printf '\r\033[K  [%2d/%2d] %s …' "$STEP_N" "$STEP_TOTAL" "$2" >&2
    "$1"
    printf '\r\033[K  [%2d/%2d] %s — %ss\n' "$STEP_N" "$STEP_TOTAL" "$2" "$((SECONDS - t0))" >&2
  else
    # Piped or logged: one plain line each, no escapes, so a log reads clean.
    printf '  [%2d/%2d] %s …\n' "$STEP_N" "$STEP_TOTAL" "$2" >&2
    "$1"
    printf '  [%2d/%2d] %s — %ss\n' "$STEP_N" "$STEP_TOTAL" "$2" "$((SECONDS - t0))" >&2
  fi
}

run_step step_panes "panes"
run_step step_prereqs "prerequisites"
run_step step_home "home"
if [ "$CHECK" = 0 ]; then bash "$ROOT/bin/vault/state-link.sh" --pin "$ROOT" || exit 1; fi
run_step step_tree "workspace tree"
run_step step_runtime "the pinned runtime"
run_step step_launchd "the macOS service layer"
run_step step_clients "the client register"
run_step step_apps "apps"
run_step step_apparmor "AppArmor profile for Electron and bwrap"
run_step step_engines "engines"
run_step step_models "models"
run_step step_work "work road"
run_step step_hnoss "Hnoss, the design door"
run_step step_local_model "the local model"
run_step step_hermes "hermes"
run_step step_profile "the machine's profile"
run_step step_identity "the seat's name"
run_step step_ward "the ward"
run_step step_snotra "the meeting ear"
run_step step_voice "the voice engines"
run_step step_a2a "the A2A mesh"
run_step step_room "the room"
run_step step_sessrumnir "the seat"
run_step step_bilskirnir "Bilskirnir, the business hall"
run_step step_backend "backend"
run_step step_host "host"
run_step step_role "role"
run_step step_heimdall "the warden"
run_step step_fleet "fleet services"
run_step step_autoboot "autoboot"
run_step step_arm "the arm"
run_step step_groa "Gróa, the updater"
run_step step_sandbox "sandbox"
run_step step_memory "memory"
run_step step_record "the record"
run_step step_smidja "the smithy"
run_step step_spa "the spa"
run_step step_omarchy "omarchy layer"
run_step step_loaders "loaders"
  run_step step_opencode_v2_plugin "opencode V2 plugin"
run_step step_codex_plugin "Codex plugin"
  run_step step_council "the council of models"
run_step step_vault "the vault"
run_step step_garmr "the hound"
run_step step_gates "gates"
run_step step_marks "marks"
run_step step_units "every unit on the pin"
# Migrations MOVE private data — that is a write, and `--check` promises none.
# Only a real run heals the home forward; the preview leaves it untouched.
if [ "$CHECK" = 0 ]; then bin/engine/ymir-migrate.sh apply >/dev/null 2>&1 || true; fi
step_auth; step_invite; step_register
[ "$CHECK" = 0 ] && step_services
[ "$CHECK" = 0 ] && step_desktop
[ "$CHECK" = 0 ] && step_validate

# The panes were raised for the Allfather to read; leave them standing when we
# made them, and close them only when the operator asks (herdr-run close-all).

printf 'install[%d]{step,status,detail}:\n' "${#IDS[@]}"
for i in "${!IDS[@]}"; do printf '  "%s","%s","%s"\n' "${IDS[$i]}" "${STATUS[$i]}" "${DETAIL[$i]}"; done
# The same rows, rendered for the eye (stderr) — the TOON above is the data a
# script reads, this is what a person gets. An install that ends in a raw table
# has no design, and design here is not decoration: it is whether a reader can
# see, at a glance, what stands, what warned, and what was skipped and why.
if [ "${STYLE_ON:-0}" = 1 ]; then
  ok=0; warn=0; skip=0; fail=0
  for s_ in "${STATUS[@]}"; do
    case "$s_" in OK) ok=$((ok+1)) ;; WARN) warn=$((warn+1)) ;; SKIP) skip=$((skip+1)) ;; FAIL) fail=$((fail+1)) ;; esac
  done
  style_rule 56
  if [ "$fail" -gt 0 ]; then
    style_line FAIL "not usable" "$fail step(s) failed — nothing below it can be trusted"
  elif [ "$warn" -gt 0 ]; then
    style_line OK   "it stands" "$ok steps done · $warn warned · $skip skipped"
  else
    style_line OK   "it stands" "$ok steps done · $skip skipped — nothing warned"
  fi
  # the warnings carry the why; they are the rows a person must read
  for i in "${!IDS[@]}"; do
    [ "${STATUS[$i]}" = WARN ] && style_line WARN "${IDS[$i]}" "${DETAIL[$i]}"
    [ "${STATUS[$i]}" = FAIL ] && style_line FAIL "${IDS[$i]}" "${DETAIL[$i]}"
  done
  # and the skips as one line, with their reasons, since they are decisions not faults
  skips=""
  for i in "${!IDS[@]}"; do [ "${STATUS[$i]}" = SKIP ] && skips="$skips ${IDS[$i]}"; done
  [ -n "$skips" ] && style_hint "skipped:$skips — each with its reason in the table above"
fi
printf '\nnext: gh auth login · register your projects in hoard/identity/projects.yaml · open http://127.0.0.1:3888/\n'

for s in "${STATUS[@]}"; do [ "$s" = FAIL ] && exit 1; done
exit 0
