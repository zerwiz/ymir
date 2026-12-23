#!/usr/bin/env bash
# groa-update.sh — Gróa, the völva who renews.
#
# Gróa is the updater shaman: she fast-forwards Brokk and every registered
# Eindri-home to the latest, then mends the tree forward (migrations, fleet
# preferences). Brokk runs her; Galdr owns the assets she must be reflected in
# when the instruction surface moves; the `groa-update` skill is her door.
#
# Fast-forward only. Never forces, never stashes, never creates a merge commit.
# Anything dirty, diverged, offline, or on a non-default branch is skipped and
# reported. Touches only Brokk repos and their worktrees — never projects/.
#
# Usage:
#   groa-update.sh [--check] [--remote <name>] [--branch <name>]
#   groa-update.sh --version
#
# The `groa-update` skill invokes her; `bin/agents/brokk-update.sh` is a back-compat
# alias. Prints one row per target, then the action lines:
#   reread-Brokk: yes|no
#   galdr-reread: yes|no                 (Galdr must refresh the owning assets)
#   nudge-eindri-homes: <id> ...|none
# and, on an apply, ONE closing verdict (plan 278):
#   groa-update: whole — every surface answers
#   groa-update: NOT whole — owed: <surface> (<risk>), …; steps stopped at their limit: …
# Exit: 0 whole (or every mend ran and any remaining owed surface was reported) · 1 the seat could
# not be seated (or the gateway did not answer) · 4 a mend failed or a step stopped at its limit · 2 usage.
# The end is always named (plan 350-a): `groa-update: held — not renewed: …` when a home or the pin was left where it
# stood, and on any exit but 0 a last line `groa-update: exit N — <why>`.
set -u
GROA_HELD=""; GROA_WHY=""; SEAT_WHY=""
groa_close() {
  local rc=$?
  [ -z "$GROA_HELD" ] || printf 'groa-update: held — not renewed: %s\n' "$GROA_HELD"
  [ "$rc" = 0 ] || printf 'groa-update: exit %s — %s\n' "$rc" "${GROA_WHY:-it stopped before its verdict; the lines above are the last it reached}"
}
trap groa_close EXIT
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

VERSION="2.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
# The registry lives in the hoard (RULES/04-hoard.md; correction 2026-09-17).
# Resolve through hoard-lib so the path can never drift again.
if [ -r "$SCRIPT_DIR/../vault/hoard-lib.sh" ]; then
  # shellcheck source=bin/vault/hoard-lib.sh
  . "$SCRIPT_DIR/../vault/hoard-lib.sh"; hoard_root _hoard
else
  _hoard="${YMIR_HOARD:-$YMIR_HOME/hodd}"
fi
REG="${BROKK_EINDRI_HOMES:-$_hoard/data/eindri-homes.md}"
REMOTE=""; BRANCH=""; CHECK=0

case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;; -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
while [ $# -gt 0 ]; do
  # AN EMPTY ARGUMENT IS NOT A FLAG (2026-11-08). Three harness surfaces passed `""` to mean "no flag"
  # for update, and this door read it as an unknown flag and exited 2 — so Gróa reported a hard failure
  # while doing the whole job. A door that only one caller understands is not a door for the fleet.
  if [ -z "${1-}" ]; then shift; continue; fi
  case "$1" in
    --check) CHECK=1; shift ;;
    --remote) REMOTE=${2-}; shift 2 ;;
    --branch) BRANCH=${2-}; shift 2 ;;
    *) GROA_WHY="usage: unknown flag $1"; printf 'error: unknown flag %s\nhelp: bin/agents/groa-update.sh [--check|--remote|--branch]\n' "$1" >&2; exit 2 ;;
  esac
done

# Inspect both ends before moving either one. Registered worker homes have their own state.
state_guard="$ROOT/bin/vault/state-link.sh"
state_args=()
[ "$CHECK" = 0 ] || state_args+=(--check)
[ "${YMIR_GROA_PIN:-on}" = off ] || state_args+=(--pin)
bash "$state_guard" "${state_args[@]}" "$ROOT" || { GROA_WHY="check the state link"; exit 1; }

# Resolve remote/branch from the master registry when the resolver is present.
if [ -x "$SCRIPT_DIR/project-git.sh" ] && "$SCRIPT_DIR/project-git.sh" list 2>/dev/null | grep -q 'ymir-platform'; then
  [ -n "$REMOTE" ] || REMOTE="$("$SCRIPT_DIR/project-git.sh" ymir-platform --field remote 2>/dev/null)"
  [ -n "$BRANCH" ] || BRANCH="$("$SCRIPT_DIR/project-git.sh" ymir-platform --field default_branch 2>/dev/null)"
fi
REMOTE="${REMOTE:-origin}"
BRANCH="${BRANCH:-main}"

# Rule 45 — an update begins by asking whether the base it will mend is the current one.
# Fetches and reports; never rebases (that is the caller's act) and never blocks a check run.
if [ -x "$ROOT/bin/gates/checks/fresh-base-check.sh" ]; then
  bash "$ROOT/bin/gates/checks/fresh-base-check.sh" 2>&1 | head -1
fi


# ── every step has a limit, and says where it is (plan 272, fault 5) ─────────────────────────────────────────
# An apply ran past ten minutes and was cut by the caller's own timeout with no word of WHICH step stalled — the pin
# had already moved. Now every step that can wait (a network, a package install, a doctor over every surface) runs
# under its own limit and prints one line when it ends: the Sól stamp, the step, how it ended, and how long it took.
# A step that hits its limit is STOPPED and NAMED, and the update goes on to the next one (a stopped step is a loud
# line and a non-zero verdict for that step, never a silent hang and never the end of the whole run).
#   gstep <label> <limit-seconds> <command…>      stdout/stderr of the command pass through; the step line goes to stderr
# Limits: YMIR_GROA_STEP_TIMEOUT (default 120) for every step; YMIR_GROA_STEP_TIMEOUT_<LABEL> for one.
[ -r "$SCRIPT_DIR/../time/sol-lib.sh" ] && . "$SCRIPT_DIR/../time/sol-lib.sh"
# How the update ends (plan 278): the owed list, the verdict line, the fault report.
. "$SCRIPT_DIR/groa-verdict-lib.sh"
command -v sol_line >/dev/null 2>&1 || sol_line() { date '+%Y-%m-%d %H:%M %Z'; }
GSTEP_STOPPED=""
# The cloth (bin/desktop/ymir-style.sh): the step lines below wear it when a human is watching.
_cloth_u="$-"; . "$SCRIPT_DIR/../desktop/ymir-style.sh"; style_init; case "$_cloth_u" in *u*) ;; *) set +u ;; esac
style_title "groa" "$([ "$CHECK" = 1 ] && echo 'checking what an update would renew' || echo 'renewing Ymir and every home it keeps')"
exec 7>&2   # step lines go to the real stderr even when the step runs inside $( … 2>&1 )
gstep() {
  local label=$1 limit=$2 var rc t0
  shift 2
  var="YMIR_GROA_STEP_TIMEOUT_$(printf '%s' "$label" | tr 'a-z-' 'A-Z_')"
  limit="${!var:-${YMIR_GROA_STEP_TIMEOUT:-$limit}}"
  t0=$SECONDS
  timeout -k 5 "$limit" "$@"; rc=$?
  # A human at a terminal gets the cloth; a pipe, CI or a log keeps the stamped line the gate tests pin
  # (bin/gates/tests/test_groa_steps.sh) — one sentence per step, no marks.
  local plain=1; [ "$STYLE_ON" = 1 ] && plain=0
  case $rc in
    0)       if [ "$plain" = 1 ]; then printf '%s — step %s: ok in %ss\n' "$(sol_line)" "$label" "$((SECONDS - t0))" >&7
             else style_line ok "$label" "ok in $((SECONDS - t0))s" 2>&7; fi ;;
    124|137) if [ "$plain" = 1 ]; then printf '%s — step %s: STOPPED at its %ss limit (ran %ss) — the update goes on, and its verdict counts this as a failure\n' "$(sol_line)" "$label" "$limit" "$((SECONDS - t0))" >&7
             else style_line fail "$label" "STOPPED at its ${limit}s limit (ran $((SECONDS - t0))s) — the update goes on; the verdict counts it" 2>&7; fi
             GSTEP_STOPPED="$GSTEP_STOPPED $label" ;;
    *)       if [ "$plain" = 1 ]; then printf '%s — step %s: failed (rc=%s) in %ss\n' "$(sol_line)" "$label" "$rc" "$((SECONDS - t0))" >&7
             else style_line fail "$label" "failed (rc=$rc) in $((SECONDS - t0))s" 2>&7; fi ;;
  esac
  return $rc
}

declare -a ROWS; NUDGE_IDS=""
reread=no
changed_surface=0

# Guarded fast-forward of one Brokk home. Sets FF_STATE/FF_DETAIL.
ff_home() { # <path> <label>
  local p="$1" label="$2"
  if [ ! -d "$p" ]; then FF_STATE="skipped"; FF_DETAIL="not found: $p"; return; fi
  if ! git -C "$p" rev-parse --is-inside-work-tree >/dev/null 2>&1; then FF_STATE="skipped"; FF_DETAIL="not a git repo"; return; fi
  local cur; cur="$(git -C "$p" branch --show-current 2>/dev/null || echo '')"
  if [ -n "$cur" ] && [ "$cur" != "$BRANCH" ]; then FF_STATE="skipped"; FF_DETAIL="on branch $cur"; return; fi
  local dirty; dirty="$(git -C "$p" status --porcelain | wc -l | tr -d ' ')"
  if [ "$dirty" != "0" ]; then
    local names; names="$(git -C "$p" status --porcelain | head -3 | cut -c4- | tr -d '"' | paste -sd, - | sed 's/,/, /g')"
    FF_STATE="skipped"; FF_DETAIL="dirty ($dirty): $names$([ "$dirty" -le 3 ] || echo ', …')"; return
  fi
  git -C "$p" fetch --quiet --prune "$REMOTE" 2>/dev/null || { FF_STATE="skipped"; FF_DETAIL="offline ($REMOTE)"; return; }
  local local_h target
  local_h="$(git -C "$p" rev-parse HEAD)"
  target="$(git -C "$p" rev-parse "$REMOTE/$BRANCH" 2>/dev/null)" || { FF_STATE="skipped"; FF_DETAIL="$REMOTE/$BRANCH missing"; return; }
  if [ "$local_h" = "$target" ]; then FF_STATE="current"; FF_DETAIL="${local_h:0:8}"; return; fi
  if ! git -C "$p" merge-base --is-ancestor "$local_h" "$target"; then FF_STATE="skipped"; FF_DETAIL="diverged"; return; fi
  if [ "$CHECK" = 1 ]; then FF_STATE="behind"; FF_DETAIL="$(git -C "$p" rev-list --count "$local_h..$target") behind"; return; fi
  if [ "$label" = "$ROOT" ] || [ "$label" = pin ]; then
    bash "$state_guard" --ref "$target" "$p" || { GROA_WHY="unsafe state in update"; exit 1; }
  fi
  if git -C "$p" merge --ff-only -q "$target" 2>/dev/null; then
    if [ "$label" = "$ROOT" ] || [ "$label" = pin ]; then
      bash "$state_guard" --check "$p" || { GROA_WHY="check the updated state link"; exit 1; }
    fi
    FF_STATE="updated"; FF_DETAIL="${local_h:0:8}..$(git -C "$p" rev-parse --short HEAD)"
    if [ -n "$(git -C "$p" diff --name-only "$local_h" "$target" -- AGENTS.md bin .agents/skills 2>/dev/null)" ]; then
      [ "$label" = "$ROOT" ] && changed_surface=1
    fi
  else FF_STATE="skipped"; FF_DETAIL="fast-forward failed"; fi
}

# A pin that is a LINK to a release (plan 275 S9) is never fast-forwarded in place. A release is a proved copy named
# for its sha; a merge inside it would run code its proof never saw. Its runtime links (.run, .a2a, .yggdrasil) and
# its .release-proved stamp are not dirt either — they made every seat read "dirty (4)" and hold its pin
# (2026-11-20). Gróa only measures the release against the remote here; when it is behind, an apply hands the move
# to runtime-deploy.sh, which builds a new release beside it, proves it and flips. Sets FF_STATE/FF_DETAIL.
release_pin_state() { # <pin-link>
  local p="$1" local_h target n
  if ! git -C "$p" rev-parse --is-inside-work-tree >/dev/null 2>&1; then FF_STATE="skipped"; FF_DETAIL="the release is not a git checkout"; return; fi
  git -C "$p" fetch --quiet --prune "$REMOTE" 2>/dev/null || { FF_STATE="skipped"; FF_DETAIL="offline ($REMOTE)"; return; }
  local_h="$(git -C "$p" rev-parse HEAD)"
  target="$(git -C "$p" rev-parse "$REMOTE/$BRANCH" 2>/dev/null)" || { FF_STATE="skipped"; FF_DETAIL="$REMOTE/$BRANCH missing"; return; }
  local named; named="$(basename "$(cd "$p" 2>/dev/null && pwd -P)")"
  case "$named" in
    [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) case "$local_h" in "$named"*) ;; *)
      # a release whose code is not the sha it is named for was moved in place; only a new build is honest
      FF_STATE="$([ "$CHECK" = 1 ] && echo behind || echo rebuild)"
      FF_DETAIL="release $named carries ${local_h:0:12} — moved in place; a new release is built and flipped"; return ;; esac ;;
  esac
  if [ "$local_h" = "$target" ]; then FF_STATE="current"; FF_DETAIL="release ${local_h:0:12}"; return; fi
  n="$(git -C "$p" rev-list --count "$local_h..$target" 2>/dev/null || echo '?')"
  if [ "$CHECK" = 1 ]; then FF_STATE="behind"; FF_DETAIL="release ${local_h:0:12}, $n behind — an update builds and flips a new release"; return; fi
  FF_STATE="rebuild"; FF_DETAIL="release ${local_h:0:12}, $n behind — a new release of ${target:0:12} is built and flipped"
}

add_row() { ROWS+=("$1"); }

# 1. This home. Gróa run from the pin itself (a release, as on a heart with no working tree) measures the release
#    and never merges inside it; the move is the release door's, below.
PIN_MOVED=0
if [ -f "$ROOT/.release-proved" ] || [ -f "$ROOT/.release-adopted" ]; then
  release_pin_state "$ROOT"
  [ "$FF_STATE" = rebuild ] && PIN_MOVED=1
else
  ff_home "$ROOT" "$ROOT"
fi
add_row "  \"$ROOT\",\"this Brokk home\",\"$FF_STATE\",\"$FF_DETAIL\""

# 1b. The PINNED runtime (plan 257 H6/H8). "Pinned" must not mean "frozen on the day the
#     machine was installed": the pin is the checkout the arm service, the arm clients and
#     Rödd execute (RULES/02 §7), so Gróa carries it forward with the homes — by the same
#     guarded fast-forward (never forced; a dirty or off-branch pin is skipped and named).
#     YMIR_GROA_PIN=off leaves it where it stands.
if [ "${YMIR_GROA_PIN:-on}" != off ] && [ -r "$SCRIPT_DIR/../pi/arm-pin-lib.sh" ]; then
  . "$SCRIPT_DIR/../pi/arm-pin-lib.sh"
  PIN_DIR=""; arm_pin_dir PIN_DIR
  if [ -n "$PIN_DIR" ]; then
    if [ "$(_arm_real "$PIN_DIR")" = "$(_arm_real "$ROOT")" ]; then
      add_row "  \"pin\",\"$PIN_DIR\",\"current\",\"the pin IS this home — carried above\""
    else
      _home_branch="$BRANCH"; arm_pin_branch BRANCH
      if [ -L "$PIN_DIR" ]; then release_pin_state "$PIN_DIR"; else ff_home "$PIN_DIR" "pin"; fi
      BRANCH="$_home_branch"; unset _home_branch
      add_row "  \"pin\",\"$PIN_DIR\",\"$FF_STATE\",\"$FF_DETAIL\""
      case "$FF_STATE" in updated|rebuild) PIN_MOVED=1 ;; esac
    fi
  elif [ "$CHECK" = 1 ]; then
    add_row "  \"pin\",\"runtime.env\",\"absent\",\"no pinned runtime is seated — an update seats it (bin/engine/runtime-seat.sh)\""
  elif [ -x "$SCRIPT_DIR/../engine/runtime-seat.sh" ]; then
    # plan 269: a machine installed before the pin was seated runs every service from its working tree.
    # Gróa does not skip it — she seats the pin through the same step the installer runs, and the units
    # follow it. Idempotent; a refusal is a named row, never a silent skip.
    if so="$(setsid timeout -k 5 "${YMIR_GROA_PIN_TIMEOUT:-180}" "$SCRIPT_DIR/../engine/runtime-seat.sh" </dev/null 2>&1)"; then
      add_row "  \"pin\",\"$(printf '%s' "$so" | grep -m1 '^cloned' | cut -f2)\",\"seated\",\"no pin was configured; it is seated now and every unit moved onto it\""
    else
      add_row "  \"pin\",\"runtime.env\",\"failed\",\"$(printf '%s' "$so" | grep -m1 '^FAIL' | cut -f2- | tr -d '"')\""
    fi
  elif [ "$CHECK" = 1 ]; then
    add_row "  \"pin\",\"runtime.env\",\"absent\",\"no pinned runtime is seated — an update seats it (bin/engine/runtime-seat.sh)\""
  elif [ -x "$SCRIPT_DIR/../engine/runtime-seat.sh" ]; then
    # plan 269: a machine installed before the pin was seated runs every service from its working tree.
    # Gróa does not skip it — she seats the pin through the same step the installer runs, and the units
    # follow it. Idempotent; a refusal is a named row, never a silent skip.
    if so="$(setsid timeout -k 5 "${YMIR_GROA_PIN_TIMEOUT:-180}" "$SCRIPT_DIR/../engine/runtime-seat.sh" </dev/null 2>&1)"; then
      add_row "  \"pin\",\"$(printf '%s' "$so" | grep -m1 '^cloned' | cut -f2)\",\"seated\",\"no pin was configured; it is seated now and every unit moved onto it\""
    else
      add_row "  \"pin\",\"runtime.env\",\"failed\",\"$(printf '%s' "$so" | grep -m1 '^FAIL' | cut -f2- | tr -d '"')\""
    fi
  else
    add_row "  \"pin\",\"runtime.env\",\"absent\",\"no pinned runtime configured (bin/engine/runtime-deploy.sh seats one)\""
  fi
fi

# 2. Registered Eindri-homes.
if [ -f "$REG" ]; then
  while IFS= read -r line; do
    case "$line" in '- '*) ;; *) continue ;; esac
    id="$(printf '%s' "$line" | sed -nE 's/^- ([^ ]+).*/\1/p')"
    host="$(printf '%s' "$line" | sed -nE 's/.*\(host: ([^;)]+).*/\1/p' | tr -d ' ')"
    home="$(printf '%s' "$line" | sed -nE 's/.*\(.*home: ([^;)]+).*/\1/p' | sed -E 's/ *(host:.*)?$//' | tr -d ' ')"
    [ -n "$id" ] || continue
    if [ -n "$host" ]; then
      root="$(printf '%s' "$line" | sed -nE 's/.*root: ([^;)]+).*/\1/p' | tr -d ' ')"
      add_row "  \"$id\",\"remote $host:${root:-$home}\",\"skipped\",\"remote route — run bin/agents/groa-update.sh on $host\""
      continue
    fi
    [ -n "$home" ] || home="$id"
    ff_home "$home" "$home"
    add_row "  \"$id\",\"$home\",\"$FF_STATE\",\"$FF_DETAIL\""
    [ "$FF_STATE" = "updated" ] && NUDGE_IDS="$NUDGE_IDS $id"
  done <"$REG"
else
  add_row "  \"-\",\"registry\",\"absent\",\"$REG (no Eindri-homes registered)\""
fi

# reread-Brokk: yes when this home's instruction surface advanced.
[ "$changed_surface" = 1 ] && reread=yes

printf 'groa[1]{state,root,remote,branch,mode}:\n  "renew","%s","%s","%s","%s"\n' "$ROOT" "$REMOTE" "$BRANCH" "$([ "$CHECK" = 1 ] && echo check || echo apply)"
GROA_HELD="$(groa_held "${ROWS[@]}")"
printf 'update[%d]{id,target,state,detail}:\n' "${#ROWS[@]}"
printf '%s\n' "${ROWS[@]}"
printf 'reread-Brokk: %s\n' "$reread"
# Galdr owns the assets; when the instruction surface moved she must be reflected
# in the same pass (the code/plan/asset agreement law).
printf 'galdr-reread: %s\n' "$reread"
# A check must not redeploy harnesses, migrate the home or restart services.
# The Codex checker proves the source, enabled registration and installed cache.
if [ "$CHECK" = 1 ]; then
  # The two faults of 2026-11-10 are REPORTED by a check and mended only by a real
  # update (the migration). A check that repaired the tree would hide the state it
  # exists to report — and the Allfather's law is that the mend arrives on an
  # INSTALLATION or an UPDATE, not on a look.
  if [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ]; then
    if "$SCRIPT_DIR/../seat/seat-reap.sh" --verify >/dev/null 2>&1; then
      printf 'seat-reap: seated and clean (migration 0019 applied)\n'
    else
      printf 'seat-reap: PENDING — a real update mends it (bin/engine/ymir-migrate.sh apply → migration 0019)\n'
      "$SCRIPT_DIR/../seat/seat-reap.sh" --verify 2>&1 | sed 's/^/  /' | head -6
    fi
  fi
  # Bilskirnir, the business hall (plan 259): a look only — setup.sh --check changes nothing.
  if [ -x "$ROOT/apps/bilskirnir/setup.sh" ]; then
    if "$ROOT/apps/bilskirnir/setup.sh" --check >/dev/null 2>&1; then
      printf 'bilskirnir: current (agent home, soul, .env, dependencies)\n'
    else
      printf 'bilskirnir: stale — a real update re-runs apps/bilskirnir/setup.sh\n'
    fi
  fi
  if command -v codex >/dev/null 2>&1; then
    command -v node >/dev/null 2>&1 || { GROA_WHY="node is required to check the Codex plugin"; printf 'FAIL — %s.\n' "$GROA_WHY" >&2; exit 1; }
    GROA_WHY="the Codex plugin check failed"
    node "$ROOT/bin/seat/codex-plugin-install.mjs" --check || exit 1
  fi
  exit 0
fi
# The seat's name is part of the update surface: scan the collision registry and
# report a drifted seat instead of silently keeping the old identity.
if [ -x "$SCRIPT_DIR/../agents/name-registry.sh" ]; then
  "$SCRIPT_DIR/../agents/name-registry.sh" scan >/dev/null 2>&1 || true
fi
if [ -x "$SCRIPT_DIR/../agents/seat-identity.sh" ]; then
  printf 'seat-identity: %s\n' "$("$SCRIPT_DIR/../agents/seat-identity.sh" --check "${YMIR_HOST:-$(hostname -s)}" 2>&1 | tail -1)"
  # the seat's own name rides into every harness AGENTS.md — never the shared Brokk
  if [ -x "$SCRIPT_DIR/../seat/seat-surface.sh" ]; then
    "$SCRIPT_DIR/../seat/seat-surface.sh" >/dev/null 2>&1 && printf 'seat-surface: the harness reads this seat'"'"'s own name\n'
  fi
  # the woven documents are answered by a merge driver — an update seats it too
  if [ -x "$SCRIPT_DIR/../records/weave-features.sh" ]; then
    "$SCRIPT_DIR/../records/weave-features.sh" --install >/dev/null 2>&1 && printf 'weave-driver: the woven documents merge by re-weaving\n'
  fi
fi
# Bilskirnir, the business hall (plan 259; the Allfather: "This application must be able to be installed
# and have common updates of Ymir when Gróa updates"). After the fast-forward its setup door renders the
# agent's soul from the home, rewrites the managed .env block, and reinstalls dependencies only when the
# lock file moved — so a running hall keeps its floor. A failed setup is named, never silent.
# plan 275 (2026-11-12): the apps are set up in the tree the icons RUN — the pin (a release once adopted) — never in
# the tree Gróa happens to run from: run by hand from ~/ymir she installed Bilskirnir and Electron into the working
# tree, and the pin every icon opens got none of it.
APPROOT="$ROOT"; _pin="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"; [ -d "$_pin/apps" ] && APPROOT="$(readlink -f "$_pin")"
if [ -x "$APPROOT/apps/bilskirnir/setup.sh" ]; then
  if gstep bilskirnir 240 "$APPROOT/apps/bilskirnir/setup.sh" >/dev/null 2>&1; then
    printf 'bilskirnir: refreshed from the home (apps/bilskirnir/setup.sh)\n'
  else
    printf 'bilskirnir: setup did not finish — run apps/bilskirnir/setup.sh and read its lines\n'
  fi
fi
# The apps in their own homes (the split, plan 01, 2026-11-19; the Allfather: "we need installation and update
# logic for all apps"). After Ymir's own update, every app with a contract updates from ITS repo into ITS home:
# build, --check, flip on green, the desk law. Each side reports its own verdict — a red app never fails Ymir's
# update, and an app still in Ymir's tree (the legacy road) is left to the lines above.
if [ -x "$APPROOT/bin/apps/apps.sh" ]; then
  # Offline nights must not raise a false alarm (2026-12-23: "Could not resolve host: github.com" made this step
  # fail in 0 s and page the operator). The app repos live on GitHub: wait for DNS to come back (a flaky line
  # resolves within ~90 s), then update; if it is still unreachable, skip quietly — the next night updates the apps.
  # GROA-DNS-BEGIN — portable probe: getent (Linux), dscacheutil (macOS), host, nslookup; with no resolver tool at all
  # the update runs rather than skips. Tries and pause are overridable for the test.
  _groa_dns_up() {
    if command -v getent >/dev/null 2>&1; then getent hosts github.com >/dev/null 2>&1; return; fi
    if command -v dscacheutil >/dev/null 2>&1; then dscacheutil -q host -a name github.com 2>/dev/null | grep -q ip_address; return; fi
    if command -v host >/dev/null 2>&1; then host github.com >/dev/null 2>&1; return; fi
    if command -v nslookup >/dev/null 2>&1; then nslookup github.com >/dev/null 2>&1; return; fi
    return 0
  }
  _apps_online=0
  for _try in $(seq 1 "${YMIR_GROA_DNS_TRIES:-9}"); do
    if _groa_dns_up; then _apps_online=1; break; fi
    sleep "${YMIR_GROA_DNS_WAIT:-10}"
  done
  # GROA-DNS-END
  if [ "$_apps_online" != 1 ]; then
    printf 'apps: skipped — offline (github.com could not be resolved; the apps update on the next night)\n'
  elif gstep apps 1800 "$APPROOT/bin/apps/apps.sh" update --all >/dev/null 2>&1; then
    printf 'apps: every app in its own home is current (bin/apps/apps.sh list)\n'
  else
    printf 'apps: an app did not update — bin/apps/apps.sh update --all names which; Ymir itself is updated\n'
    # a release build that fails must not be visible only inside this output (plan 430, P-0193)
    bash "$SCRIPT_DIR/../notify/send.sh" --source engine --severity HIGH --key release-failed:apps \
      --message "a release build failed during the update: bin/apps/apps.sh update --all did not finish" >/dev/null 2>&1 || true
  fi
fi
if [ -n "${NUDGE_IDS# }" ]; then printf 'nudge-eindri-homes: %s\n' "${NUDGE_IDS# }"; else printf 'nudge-eindri-homes: none\n'; fi

# Keep the whole fleet on the fleet preferences (writes each home's gitignored
# state/; never touches a tracked tree).
[ -x "$SCRIPT_DIR/../fleet/fleet-apply.sh" ] && { gstep fleet-apply 60 "$SCRIPT_DIR/../fleet/fleet-apply.sh" >/dev/null 2>&1 || true; }

# Heal this home forward (structure migrations) after every update.
[ -x "$SCRIPT_DIR/../engine/ymir-migrate.sh" ] && { gstep migrate 120 "$SCRIPT_DIR/../engine/ymir-migrate.sh" apply >/dev/null 2>&1 || true; }
# The seat sweep's hook, re-seated after every update (the Allfather, 2026-11-10: it comes
# on INSTALLATIONS AND UPDATES, for pi, opencode and claude seats alike). The migration
# above heals the two structural faults; this seats the door that closes finished seats.
if [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ]; then
  if gstep seat-reap 60 "$SCRIPT_DIR/../seat/seat-reap.sh" --install >/dev/null 2>&1; then
    printf 'seat-reap: the sweep is seated on every harness on this host\n'
  else
    printf 'seat-reap: a harness on this host is NOT seated — bin/seat/seat-reap.sh --check names it\n'
  fi
fi
# The MCP set, re-seated after every update (plan 324 F11): the same named merge install runs, so a
# setting the house owns — `openUi: false`, no browser tab per tool call — reaches every seat by update,
# never by a hand on one box.
if [ -x "$SCRIPT_DIR/../bridge/mcp-config.sh" ]; then
  if gstep mcp-seat 60 "$SCRIPT_DIR/../bridge/mcp-config.sh" seat >/dev/null 2>&1; then
    printf 'mcp-seat: every harness carries the MCP set (pi: no UI window per call)\n'
  else
    printf 'mcp-seat: a harness is NOT seated — bin/bridge/mcp-config.sh seat --check names it\n'
  fi
fi
# the hound's units are rendered from the repo, so an update re-seats them
# A refresh that waits on a console, a polkit prompt or a missing unit must not
# stall the whole update: bound it, detach it, and never let it hold our fds.
if [ -x "$SCRIPT_DIR/../ward/garmr.sh" ]; then
  setsid timeout -k 2 "${YMIR_GROA_GARMR_TIMEOUT:-15}" \
    "$SCRIPT_DIR/../ward/garmr.sh" refresh </dev/null >/dev/null 2>&1 || true
fi

# Gróa's own body is rendered from the repo too: an update re-seats her, so the
# features of the new tree are the features she runs. Never fatal.
if [ -x "$SCRIPT_DIR/groa-agent/seat.sh" ]; then
  setsid timeout -k 2 "${YMIR_GROA_SEAT_TIMEOUT:-20}" \
    "$SCRIPT_DIR/groa-agent/seat.sh" --quiet </dev/null >/dev/null 2>&1 || true
fi

# The Electron runtime is MENDS-FORWARD after every update (the Allfather, 2026-11-08:
# "all updates on all machines must solve this better for all kind of users"). npm 11+
# gates the postinstall, so an update can install the package and leave no binary; the
# ensure door lands it from the machine's own cache, or from the network behind a mirror.
# Never fatal, never silent: it prints a line and Eir judges the result below.
if [ -x "$SCRIPT_DIR/../desktop/electron-ensure.sh" ]; then
  if eo="$(gstep electron 180 "$SCRIPT_DIR/../desktop/electron-ensure.sh" ensure --root "${APPROOT:-$ROOT}" --quiet 2>&1)"; then
    printf 'electron: every installed surface answers --version\n'
  else
    printf 'electron: NOT mended — %s\n' "$(printf '%s' "$eo" | grep -m1 '"FAIL"' || printf 'see bin/desktop/electron-ensure.sh status')"
  fi
fi

# Hnoss's model door is MENDS-FORWARD too: the launcher, the pi MCP entry and the
# Bifrost door that reaches pi's provider are seated by the ensure door, so an update
# never leaves a design generation on a stale hand-copy (2026-11-10). Never fatal.
if [ -x "$SCRIPT_DIR/../pi/hnoss-ensure.sh" ]; then
  if ho="$(gstep hnoss 90 "$SCRIPT_DIR/../pi/hnoss-ensure.sh" ensure 2>&1)"; then
    printf 'hnoss: model door seated — %s\n' "$(printf '%s' "$ho" | grep -m1 '^\[hnoss\]' | sed 's/^\[hnoss\] //' || printf 'launcher + pi MCP entry')"
  else
    printf 'hnoss: NOT mended — %s\n' "$(printf '%s' "$ho" | tail -1)"
  fi
fi

# The pin moved, so the units that execute it are restarted and PROVED by the one door that
# owns that move (bin/engine/runtime-deploy.sh) — a moved pin whose services still run the
# old code is the same lie as a stale one. Bounded and never fatal; the line is the record.
if [ "$PIN_MOVED" = 1 ] && [ -x "$SCRIPT_DIR/../engine/runtime-deploy.sh" ]; then
  # a pin that is a link to a release builds a whole new release before it flips (plan 275 S9): minutes, not seconds
  _pin_dir="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"; _pin_limit=180; [ -L "$_pin_dir" ] && _pin_limit=1800
  if ro="$(gstep pin-deploy "${YMIR_GROA_PIN_TIMEOUT:-$_pin_limit}" setsid "$SCRIPT_DIR/../engine/runtime-deploy.sh" </dev/null 2>&1)"; then
    printf 'pin: moved and every unit settled — %s\n' "$(printf '%s' "$ro" | tail -1)"
  else
    printf 'pin: moved, but a unit did not settle — %s\n' "$(printf '%s' "$ro" | grep -m1 FAIL || printf '%s' "$ro" | tail -1)"
  fi
fi

# Every app's shortcut, on every platform, from the one command (plan 275 S11–S12): written by every update, so a
# shortcut can never be older than the code it opens. Linux entries always; Windows Start-menu shortcuts from WSL;
# ~/Applications on macOS. The check names what is owed; it is never fatal to the update.
if [ -x "$SCRIPT_DIR/../desktop/shortcuts.sh" ]; then
  if [ "$CHECK" = 1 ]; then
    if "$SCRIPT_DIR/../desktop/shortcuts.sh" --check >/dev/null 2>&1; then printf 'shortcuts: every app has its shortcut\n'
    else printf 'shortcuts: owed — bin/desktop/shortcuts.sh writes them\n'; fi
  elif so="$(gstep shortcuts 60 "$SCRIPT_DIR/../desktop/shortcuts.sh" 2>&1)"; then
    printf 'shortcuts: %s written (%s)\n' "$(printf '%s' "$so" | grep -c '"written"')" "$(printf '%s' "$so" | sed -n '2p' | tr -d ' "')"
  else
    printf 'shortcuts: FAILED — %s\n' "$(printf '%s' "$so" | grep -m1 -E 'OWED|FAIL' | tr -d '"')"
  fi
fi

# Whatever else writes a unit — an installer run from a worktree, a hand — is caught here: the one writer
# (bin/engine/units.sh, register config/units.yaml) moves any Ymir unit or launcher still on a working tree
# onto the pin and logs the old line (plan 269). Idempotent; a check run only reports.
if [ "${YMIR_GROA_PIN:-on}" != off ] && [ -x "$SCRIPT_DIR/../engine/units.sh" ]; then
  if [ "$CHECK" = 1 ]; then
    if uo="$("$SCRIPT_DIR/../engine/units.sh" check 2>&1)"; then printf 'units: every Ymir unit and launcher is on the pin\n'
    else printf 'units: %s off the pin or unregistered — an update moves them\n' "$(printf '%s' "$uo" | grep -cE 'OFF-PIN|UNREGISTERED|ABSENT')"; fi
  elif [ "$PIN_MOVED" != 1 ]; then  # a moved pin was just written by runtime-deploy
    if uo="$(gstep units-write "${YMIR_GROA_PIN_TIMEOUT:-180}" "$SCRIPT_DIR/../engine/units.sh" write 2>&1)"; then
      printf 'units: %s moved onto the pin\n' "$(printf '%s' "$uo" | grep -cE '"(moved|written)"')"
    else printf 'units: a unit could not be written — %s\n' "$(printf '%s' "$uo" | grep -m1 FAIL | tr -d '"')"; fi
  fi
fi

# Eir checks after every update, then MENDS what an update may mend, then checks again (plan 278:
# "it needs to finish the installs"). Only a surface config/surfaces.yaml calls `safe` is mended
# unattended; an `ask` surface (a download, root, a change to what the user runs) and a `never` surface
# are named as OWED with the exact command. The closing line below carries the verdict.
EIR_OWED=""; EIR_FAILED=""
if [ -x "$SCRIPT_DIR/eir-doctor.sh" ]; then
  if eir_out="$(gstep eir 240 "$SCRIPT_DIR/eir-doctor.sh" check 2>&1)"; then
    printf 'eir: check clean\n'
  else
    eir_broken="$(printf '%s' "$eir_out" | sed -n '2s/.*,\([0-9][0-9]*\)$/\1/p')"
    printf 'eir: %s surface(s) broken — mending the safe ones\n' "${eir_broken:-?}"
    mend_out="$(gstep eir-mend 420 "$SCRIPT_DIR/eir-doctor.sh" fix --safe 2>&1)" || true
    EIR_FAILED="$(printf '%s\n' "$mend_out" | sed -n 's/^eir: could not mend \([A-Za-z0-9_]*\) .*/\1/p' | paste -sd' ' -)"
    printf '%s\n' "$mend_out" | grep -E '^eir: (mended|could not mend)' | sed 's/^/  /'
    if eir_out="$(gstep eir-recheck 240 "$SCRIPT_DIR/eir-doctor.sh" check 2>&1)"; then
      printf 'eir: check clean after mending\n'
    else
      EIR_OWED="$(groa_owed_from "$eir_out")"
      # An Eir that printed no owed rows (an older Eir, or one that stopped) is still not whole.
      [ -n "$EIR_OWED" ] || EIR_OWED="eir ask"
      printf 'eir: %s surface(s) still owed after mending\n' "$(printf '%s\n' "$EIR_OWED" | grep -c .)"
    fi
  fi
fi

# Codex uses the SAME deployment door as first setup. A failed refresh fails the
# update; a source file existing in the repo is not proof that Codex loads it.
if command -v codex >/dev/null 2>&1; then
  if command -v node >/dev/null 2>&1 && gstep codex-plugin 120 node "$ROOT/bin/seat/codex-plugin-install.mjs"; then
    printf 'codex plugin: refreshed and verified\n'
  else
    printf 'FAIL — the Codex plugin could not be refreshed; this update is NOT complete.\n' >&2
    seat_failed=1; SEAT_WHY="${SEAT_WHY:+$SEAT_WHY, }the Codex plugin"
  fi
fi

# REBIND the harness surfaces (Valknut). An update pulls new agents, skills and
# Pi extensions into the tree, but the harnesses load them from their OWN homes —
# Pi reads ${HOME}/.pi/agent/extensions/. Without this step a merged extension
# fix sits in the repo while the RUNNING harness keeps the old code, which is how
# a hand-copy became necessary (2026-09-23). No installation or update should
# leave the surfaces stale: bind them here, every time.
if [ -x "$SCRIPT_DIR/../seat/valknut-load.sh" ]; then
  print_step "loaders" 2>/dev/null || printf '  loaders: '
  # An update that leaves the phone gateway broken is NOT complete, for the same reason the
  # seat is not complete: extensions that were seated but never re-proved stay broken quietly.
  if [ -x "$SCRIPT_DIR/tools/ymir-gateway/smoke.sh" ]; then
    if gstep gateway-smoke 60 bash "$SCRIPT_DIR/tools/ymir-gateway/smoke.sh" >/dev/null 2>&1; then
      printf 'gateway: ok — ymir-gateway answers after the update\n'
    else
      printf 'FAIL — ymir-gateway smoke test failed after this update.\n'
      printf '      run bash tools/ymir-gateway/smoke.sh (YMIR_LIVE=1 to include the local rail)\n' >&2
      GATEWAY_FAILED=1
    fi
  fi

  # THE HOME: an update cannot assume the home exists. Measured 2026-11-02 — a fresh operator was told
  # "everything private lives in your home" and then met an empty directory. An update that finds it missing
  # says so in plain words and lays it out; it never guesses and never overwrites.
  if [ -x "$SCRIPT_DIR/../engine/home-seed.sh" ]; then
    if [ "${CHECK:-0}" = "1" ]; then
      if bash "$SCRIPT_DIR/../engine/home-seed.sh" --check >/dev/null 2>&1; then
        printf 'home: shelves complete\n'
      else
        printf 'home: shelves incomplete — an update would lay them out (bin/engine/home-seed.sh)\n'
      fi
    else
      gstep home-seed 60 bash "$SCRIPT_DIR/../engine/home-seed.sh" --yes >/dev/null 2>&1 \
        && printf 'home: shelves laid out and readme written\n' \
        || printf 'home: home-seed could not lay the shelves out — run bin/engine/home-seed.sh and read its rows\n'
    fi
  fi
  # THE HARNESSES: an update that leaves a user's agent reading last month's law, or running without the
  # house's extensions, is not an update (RULES/13, 2026-11-02; his word: "all extentons and packets to all
  # harnesses must come on uptaaes"). One verb does all of it, per harness the descriptors know about —
  # contracts, plugins, hooks, rules — and it NAMES what it will not merge blindly (a user's own JSON).
  if [ -x "$SCRIPT_DIR/../seat/harness-extensions-install.sh" ]; then
    if [ "${CHECK:-0}" = "1" ]; then
      # --check changes NOTHING: report, never write (an updater that writes during a dry run is not a dry run)
      if bash "$SCRIPT_DIR/../seat/harness-extensions-install.sh" --check >/dev/null 2>&1; then
        printf 'harnesses: extensions and contracts current\n'
      else
        printf 'harnesses: extensions or contracts are stale — an update would refresh them\n'
      fi
    elif ! bash "$SCRIPT_DIR/../seat/harness-extensions-install.sh" --check >/dev/null 2>&1; then
      if gstep harness-extensions 240 bash "$SCRIPT_DIR/../seat/harness-extensions-install.sh" >/dev/null 2>&1; then
        printf 'harnesses: extensions and contracts refreshed on every harness present\n'
      else
        printf 'FAIL — the harness extensions could not be refreshed.\n' >&2
        printf '      run bin/seat/harness-extensions-install.sh and read its rows\n' >&2
        seat_failed=1; SEAT_WHY="${SEAT_WHY:+$SEAT_WHY, }the harness extensions"
      fi
    else
      printf 'harnesses: extensions and contracts current\n'
    fi
  fi
  # THE MODES (plan 347): renew the installed modes' untouched copies; an edited one is left and named. A home with
  # none installed does nothing, and a dry run writes nothing.
  if [ "${CHECK:-0}" != "1" ] && [ -x "$SCRIPT_DIR/mode.sh" ]; then
    gstep modes 60 bash "$SCRIPT_DIR/mode.sh" update >/dev/null 2>&1 \
      || printf 'modes: not renewed — run bin/agents/mode.sh update and read its rows\n'
  fi
  if [ -x "$SCRIPT_DIR/../seat/harness-contract-install.sh" ]; then
    if ! bash "$SCRIPT_DIR/../seat/harness-contract-install.sh" --check >/dev/null 2>&1; then
      bash "$SCRIPT_DIR/../seat/harness-contract-install.sh" >/dev/null 2>&1 \
        && printf 'harness contracts: relinked to the seat contract\n' \
        || { printf 'FAIL — a harness contract is stale and could not be relinked.\n' >&2; seat_failed=1; SEAT_WHY="${SEAT_WHY:+$SEAT_WHY, }a harness contract"; }
    fi
  fi
  if [ "${CHECK:-0}" = "1" ]; then
    printf 'rebound: skipped (check mode writes nothing)\n'
  elif gstep valknut-load 240 "$SCRIPT_DIR/../seat/valknut-load.sh" --all --global >/dev/null 2>&1; then
    printf 'rebound (agents · skills · pi extensions)\n'
  else
    # A seat that could NOT be seated is not updated. This used to WARN and carry
    # on, which is how an extension fix merged but never loaded (2026-09-30).
    printf 'FAIL — valknut-load could not seat the seat; this update is NOT complete.\n' >&2
    printf '      run bin/seat/valknut-load.sh --status, then bin/seat/verify-seat.sh\n' >&2
    seat_failed=1; SEAT_WHY="${SEAT_WHY:+$SEAT_WHY, }valknut-load"
  fi
  # The Gná arm's session side (plan 177 H4): re-seated on every update, so a harness that HAS a
  # hook surface is never left unarmed by an update that moved the code under its feet. This block is
  # in the APPLY path only (a dry run writes nothing, and this door exits before it in --check). A
  # host without Hermes is a named skip, never a silent pass (RULES/25).
  if [ -x "$SCRIPT_DIR/../pi/arm.sh" ]; then
    if ! command -v hermes >/dev/null 2>&1; then
      printf 'arm: no Hermes on this host — no session hook to seat\n'
    elif gstep arm-hook 60 bash "$SCRIPT_DIR/../pi/arm.sh" hook hermes --install >/dev/null 2>&1; then
      printf 'arm: hermes session hook re-seated (the session-start digest has a door)\n'
    else
      printf 'arm: hermes session hook could not be seated — run bin/pi/arm.sh hook hermes --install\n'
    fi
  fi
fi

if [ -n "$GSTEP_STOPPED" ]; then
  printf '%s — groa-update: steps STOPPED at their limits:%s — run each by hand to see why\n' "$(sol_line)" "$GSTEP_STOPPED" >&2
fi

# What CHANGED for you, since your last update. Every change carries a note in
# docs/fixes/; until now nothing printed them, so an updating user saw "updated" and
# nothing else. This is the reader that closes the loop (plan 66 §7). (It sat after the
# final `exit` until 2026-11-12, so it never ran — plan 278 moved it above the verdict.)
if [ -x "$ROOT/bin/gates/update-notes.sh" ]; then
  printf '\n'
  bash "$ROOT/bin/gates/update-notes.sh" || true
fi

# THE LAST LINE TELLS THE TRUTH (plan 278). "whole", or each surface still owed and each step that hit
# its limit, with the exact command — never a closing line that says done while installs are owed. A
# timeout is a failure here, not a note. The operator may accept a surface as owed on this machine
# ($YMIR_HOME/config/owed-accepted.txt): it is still named, but it no longer fails the update.
GROA_ROLE="$(timeout 10 "$SCRIPT_DIR/../fleet/role.sh" resolve 2>/dev/null | head -1)"
GROA_COMMIT="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null)"
export GROA_ROLE GROA_COMMIT
printf '\n'
verdict="$(groa_verdict "$EIR_OWED" "$GSTEP_STOPPED" "$(groa_accepted "${YMIR_HOME:-}/config/owed-accepted.txt")" "$EIR_FAILED")"
verdict_rc=$?
printf '%s\n' "$verdict"
if [ -n "$EIR_OWED$GSTEP_STOPPED$EIR_FAILED" ]; then
  # One dated report per NEW owed set, in the home: the brief for the one smith (plan 275, phase B).
  report="$(groa_fault_report "${_hoard:-}/state/groa/faults" "$EIR_OWED" "$GSTEP_STOPPED")"
  [ -n "$report" ] && printf 'groa-update: the fault report — %s\n' "$report"
fi

# The seating verdict is the update's verdict: a seat that could not be seated is
# not updated, and the caller must be able to SEE that in an exit code.
if [ "${seat_failed:-0}" != 0 ]; then
  GROA_WHY="seating failed, the tree moved but the seat did not: $SEAT_WHY"
  exit 1
fi
# A flag nobody reads is a gate that reports and does not fail — the exact shape of fault
# this file already refuses. Fail the update when the gateway did not answer.
[ "${GATEWAY_FAILED:-0}" = 0 ] || { GROA_WHY="the ymir-gateway smoke test failed after this update"; exit 1; }
# Exit 4: the tree and the seat moved, but installs are owed or a step stopped (plan 278). Distinct from
# 1 (seating failed) so a caller can tell "not updated" from "updated, not whole".
if [ "$verdict_rc" = 0 ]; then style_next "ymir raise — lift the hall on the renewed tree" "ymir eir — diagnose every surface"
else style_next "ymir eir fix — mend what is still owed" "ymir groa --check — see what is behind"; fi
[ "$verdict_rc" = 0 ] || GROA_WHY="$(printf '%s\n' "$verdict" | sed -n '1s/^groa-update: //p')"
exit "$verdict_rc"
