#!/usr/bin/env bash
# valknut-load.sh — Valknut, the knot that binds the repo distro into each tool's
# load path. Galdr-style: TOON output, structured errors, no prompts, idempotent.
#
# The repo is the source of truth: agents live in `.agents/agents/`, skills in
# `.agents/skills/`, Pi extensions in `.pi/extensions/`, the backend in
# `bin/` + `.agents/backend/`. This command binds them where each harness looks.
#
# Usage:
#   bin/seat/valknut-load.sh [--opencode] [--pi] [--global] [--status] [--all]
#   bin/seat/valknut-load.sh --check        # is the extension home ONE home, and every figure linked? (exit 1 if not)
#   bin/seat/valknut-load.sh --check-agents # does each harness link exactly the figures in .agents/agents?
#   bin/seat/valknut-load.sh --link-agents  # generate those links, and nothing else
#   bin/seat/valknut-load.sh --ext-home     # which extension tree serves THIS tree?
#   bin/seat/valknut-load.sh --seal         # a worktree of the seat carrying its own .pi/extensions:
#                                           #   apply the sparse exclusion (refused over local edits)
#   bin/seat/valknut-load.sh --install      # seat the post-merge hook (bind on merge)
#   bin/seat/valknut-load.sh --version | -v
#
# Exit: 0 ok, 1 error, 2 usage.
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
AGENTS="$ROOT/.agents/agents"
PI_LOCAL="$ROOT/.pi/agents"
PI_GLOBAL="${HOME}/.pi/agent/agents"
# Pi extensions have ONE home: the repo's `.pi/extensions/` tree (RULES/13;
# commit ac5fd8ad, 2026-10-04). Pi loads BOTH that project tree and the global
# ${HOME}/.pi/agent/extensions/ and does not de-duplicate, so an extension in both
# registers its tools twice and pi exits with a tool-name conflict — no agent can be
# seated. This loader therefore DEPLOYS NOTHING: it keeps the global home free of any
# extension that also stands in the project tree, and writes the root record the
# extensions read back.
# A pinned runtime wins over the working tree (RULES/02 §7): the extensions a harness loads must be the ones
# a deployment proved, never whatever branch an agent left checked out. $YMIR_HOME/config/runtime.env names it.
# The pin comes from the ONE resolver (bin/pi/arm-pin-lib.sh): it expands the literal `$HOME` runtime.env
# carries, which a bare sed did not — so the pin was silently ignored and a Gróa run from a working tree
# bound that tree into the seat's settings (2026-11-12, 44 refused extensions). The pin wins whichever
# checkout runs this loader; the working tree is the answer only on a machine with no pin.
_pin=""
[ -r "$ROOT/bin/pi/arm-pin-lib.sh" ] && . "$ROOT/bin/pi/arm-pin-lib.sh" 2>/dev/null && arm_pin_dir _pin
[ -z "${PI_EXT_SRC:-}" ] && [ -n "$_pin" ] && [ -d "$_pin/.pi/extensions" ] && PI_EXT_SRC="$_pin/.pi/extensions"
PI_EXT_SRC="${PI_EXT_SRC:-$ROOT/.pi/extensions}"
unset _pin
# Which runtime a root agent loads (runtime-root.sh, the one reader). --check and the root record both ask.
YMIR_RUNTIME_ROOT=""; YMIR_RUNTIME_SOURCE="checkout"; YMIR_RUNTIME_REASON=""
[ -r "$ROOT/bin/seat/runtime-root.sh" ] && . "$ROOT/bin/seat/runtime-root.sh" && ymir_runtime_resolve "$ROOT"
# The operator's home, through the ONE resolver (RULES/07). A render never guesses: if the home
# cannot be resolved, config_out refuses rather than write a placeholder path.
YMIR_HOME_RESOLVED=""
[ -r "$ROOT/bin/vault/hoard-lib.sh" ] && . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && ymir_home_root YMIR_HOME_RESOLVED 2>/dev/null
PI_EXT_HOME="${PI_EXT_HOME:-${HOME}/.pi/agent/extensions}"
PI_SETTINGS="${PI_SETTINGS:-${HOME}/.pi/agent/settings.json}"
OC_LOCAL="$ROOT/.opencode/agents"
SKILLS="$ROOT/.agents/skills"

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

for a in "$@"; do
  case "$a" in
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
  esac
done

MODE_OPENCODE=0; MODE_PI=0; MODE_HERMES=0; MODE_GLOBAL=0; MODE_INSTALL=0; MODE_STATUS=0; MODE_CHECK=0; MODE_EXT_HOME=0; MODE_SEAL=0; MODE_CHECK_AGENTS=0; MODE_LINK_AGENTS=0
for a in "$@"; do
  case "$a" in
    --opencode) MODE_OPENCODE=1 ;;
    --pi|--agents) MODE_PI=1 ;;
    --hermes) MODE_HERMES=1 ;;
    --global) MODE_GLOBAL=1 ;;
    --status) MODE_STATUS=1 ;;
    --check) MODE_CHECK=1 ;;
    --ext-home) MODE_EXT_HOME=1 ;;
    --seal) MODE_SEAL=1 ;;
    --check-agents) MODE_CHECK_AGENTS=1 ;;
    --link-agents) MODE_LINK_AGENTS=1 ;;
    --all) MODE_OPENCODE=1; MODE_PI=1; MODE_HERMES=1 ;;
    --install) MODE_INSTALL=1 ;;
    *) printf 'error: unknown flag %s\nhelp: bin/seat/valknut-load.sh [--opencode|--pi|--global|--status|--check|--check-agents|--link-agents|--ext-home|--seal|--all]\n' "$a" >&2; exit 2 ;;
  esac
done

# ── ONE HOME ACROSS A WORKTREE (2026-10-24) ─────────────────────────────────
# A Yggdrasil worktree is the SAME repository as the seat root, so its
# `.pi/extensions/` is one home seen twice, never two homes. It used to be checked
# out like any other file, so a pi seat inside it loaded eighteen extensions twice,
# every tool name collided, pi exited, and the dispatcher typed the brief into the
# bare shell that was left (docs/fixes/agents/2026-10-24-the-errand-that-looked-alive.md).
# `bin/forge/yggdrasil.sh create` now excludes that path by a per-worktree
# sparse-checkout. This resolver is how every mode sees the difference:
#
#   own          this tree carries the extension home (the normal case)
#   absent       this tree carries none, and is NOT a worktree of the seated tree
#   shared       a worktree of the seated tree with no copy of its own — ONE home,
#                served by the seated tree
#   shared-link  that worktree points at the seated tree by symlink (works, but the
#                shipped shape is the sparse exclusion: a symlink shows as deleted
#                tracked files)
#   shared-copy  that worktree carries its OWN `.pi/extensions` — a genuine second
#                home, and exactly the fault
#
# A tree of a DIFFERENT repository is never "shared": it is its own home and must
# pass on its own terms.
git_common_dir() {  # <dir> -> absolute shared git dir, or nothing
  local d
  d="$(git -C "$1" rev-parse --git-common-dir 2>/dev/null)" || return 0
  [ -n "$d" ] || return 0
  case "$d" in /*) ;; *) d="$1/$d" ;; esac
  ( cd "$d" 2>/dev/null && pwd -P )
}

pi_ext_seat_root() {  # the recorded seat root that still holds a live bin/, or nothing
  local pointer="$PI_EXT_HOME/.ymir-root" line
  [ -r "$pointer" ] || return 0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    [ -x "$line/bin/pi/syn-watch-arm.sh" ] && { printf '%s' "$line"; return 0; }
  done <"$pointer"
}

# Sets PI_EXT_SEAT, PI_EXT_STATE and PI_EXT_SERVING (the tree pi really loads).
pi_ext_resolve() {
  PI_EXT_SEAT="$(pi_ext_seat_root)"
  PI_EXT_SERVING="$PI_EXT_SRC"
  if [ -e "$PI_EXT_SRC" ] || [ -L "$PI_EXT_SRC" ]; then PI_EXT_STATE=own; else PI_EXT_STATE=absent; fi
  [ -n "$PI_EXT_SEAT" ] || return 0
  [ "$PI_EXT_SEAT" = "$ROOT" ] && return 0
  # THE SAME TREE, SPELLED TWO WAYS, IS ONE TREE (2026-12-12). The seat root is recorded as the release's real
  # path, and the check is run from `~/ymir-runtime`, the symlink to it. On heimdall the two strings differed, the
  # release carries its own `.git`, so both resolved to one repository, and the pin was judged a worktree of itself
  # that "carries its OWN .pi/extensions" — two FAILs on a whole seat.
  [ "$(cd "$PI_EXT_SEAT" 2>/dev/null && pwd -P)" = "$(cd "$ROOT" 2>/dev/null && pwd -P)" ] && return 0
  local here seat
  here="$(git_common_dir "$ROOT")"; seat="$(git_common_dir "$PI_EXT_SEAT")"
  [ -n "$here" ] && [ "$here" = "$seat" ] || return 0   # a different repository: not shared
  # The question is what THIS tree carries. When a pin serves, PI_EXT_SRC is the pin's tree, and asking it
  # blamed the pin's extensions on a worktree that holds none (2026-12-10).
  local mine="$ROOT/.pi/extensions" pinned=0
  [ "$PI_EXT_SRC" = "$mine" ] || pinned=1
  if [ ! -e "$mine" ] && [ ! -L "$mine" ]; then
    PI_EXT_STATE=shared
    [ "$pinned" = 1 ] && [ -d "$PI_EXT_SRC" ] || PI_EXT_SERVING="$PI_EXT_SEAT/.pi/extensions"
  elif [ -L "$mine" ]; then
    PI_EXT_STATE=shared-link
    PI_EXT_SERVING="$(cd "$mine" 2>/dev/null && pwd -P)"
    [ -n "$PI_EXT_SERVING" ] || PI_EXT_SERVING="$mine"
  else
    PI_EXT_STATE=shared-copy
  fi
}

pi_ext_resolve

# ── --seal: EVERY ROAD THAT MAKES A WORKTREE LEAVES ONE HOME (plan 405, F5) ──────
# `yggdrasil.sh create` excludes .pi/extensions by a per-worktree sparse-checkout, but a worktree
# made on another road (herdr-run re-attaching an existing branch: a plain `git worktree add`) came
# out with its own copy, and a pi seated there loaded every extension twice. This is the one seal
# every road calls after it makes a worktree. It acts only on a worktree of the SEATED repository
# (state shared-copy), never on the seat tree or another repository, and never over local edits.
if [ "$MODE_SEAL" = "1" ]; then
  # A LINKED worktree (its git dir is not the common dir) that holds a real .pi/extensions directory.
  # Judged on the worktree itself, so a pinned runtime (which the resolver reads instead) hides nothing.
  _seal_linked=0
  [ "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
    != "$(git -C "$ROOT" rev-parse --path-format=absolute --git-dir 2>/dev/null)" ] && _seal_linked=1
  if [ "$_seal_linked" = 0 ]; then
    printf 'seal[1]{tree,state,action}:\n  "%s","%s","none — not a linked worktree"\n' "$ROOT" "$PI_EXT_STATE"; exit 0
  fi
  if [ ! -d "$ROOT/.pi/extensions" ] || [ -L "$ROOT/.pi/extensions" ]; then
    printf 'seal[1]{tree,state,action}:\n  "%s","%s","none — already one home"\n' "$ROOT" "$PI_EXT_STATE"; exit 0
  fi
  if [ -n "$(git -C "$ROOT" status --porcelain -- .pi/extensions 2>/dev/null)" ]; then
    printf 'error: %s/.pi/extensions carries local changes; sealing would hide them\nhelp: commit or move them, then: bin/seat/valknut-load.sh --seal\n' "$ROOT" >&2
    exit 1
  fi
  if ! git -C "$ROOT" sparse-checkout set --no-cone '/*' '!/.pi/extensions/' >/dev/null 2>&1; then
    printf "error: could not apply the sparse exclusion in %s\nhelp: git -C %s sparse-checkout set --no-cone '/*' '!/.pi/extensions/'\n" "$ROOT" "$ROOT" >&2
    exit 1
  fi
  pi_ext_resolve
  if [ -e "$ROOT/.pi/extensions" ]; then
    printf 'error: %s/.pi/extensions is still checked out after the seal\n' "$ROOT" >&2; exit 1
  fi
  printf 'seal[1]{tree,state,action}:\n  "%s","%s","sparse: .pi/extensions not checked out"\n' "$ROOT" "$PI_EXT_STATE"
  exit 0
fi

if [ "$MODE_EXT_HOME" = "1" ]; then
  printf 'ext-home[1]{tree,state,seat_root,serving}:\n  "%s","%s","%s","%s"\n' \
    "$PI_EXT_SRC" "$PI_EXT_STATE" "${PI_EXT_SEAT:-}" "$PI_EXT_SERVING"
  exit 0
fi

# Agents for every harness: `.agents/agents/` is canonical, and each harness dir
# is a directory of symlinks into it (Rule 02), GENERATED here, never hand-made.
# opencode names an agent by its `name:` frontmatter (bragi.md ->
# bragi-marketer.md), the others by the profile file name.
AGENT_HARNESSES=".claude .codex .cursor .pi .opencode"
agent_name_of() {  # <profile> -> the frontmatter `name:`
  sed -n 's/^name:[[:space:]]*//p' "$1" 2>/dev/null | head -1 | tr -d '[:space:]'
}
agent_link_name() {  # <harness> <profile> -> the link's file name
  local n
  if [ "$1" = .opencode ]; then n="$(agent_name_of "$2")"; [ -n "$n" ] && printf '%s.md' "$n"
  else basename "$2"; fi
}
link_agents() {  # <harness> → binds <harness>/agents, prints the count
  local dir="$ROOT/$1/agents" made=0 f want
  [ -d "$ROOT/$1" ] || return 1
  mkdir -p "$dir" || return 1
  for f in "$AGENTS"/*.md; do
    [ -e "$f" ] || continue
    want="$(agent_link_name "$1" "$f")"; [ -n "$want" ] || continue
    ln -sfn "../../.agents/agents/$(basename "$f")" "$dir/$want" 2>/dev/null || return 1
    made=$((made + 1))
  done
  printf '%s' "$made"
}
# One row per harness, `<figures>=<links>`; every missing, wrong or leftover link
# is named. Returns the number of harnesses that do not match.
check_agents() {
  local h dir f want n_src n_ok faults bad=0 expected l
  n_src=0; for f in "$AGENTS"/*.md; do [ -e "$f" ] && n_src=$((n_src + 1)); done
  for h in $AGENT_HARNESSES; do
    [ -d "$ROOT/$h" ] || continue
    dir="$ROOT/$h/agents"; n_ok=0; faults=""; expected=" "
    for f in "$AGENTS"/*.md; do
      [ -e "$f" ] || continue
      want="$(agent_link_name "$h" "$f")"
      if [ -z "$want" ]; then faults="$faults $(basename "$f") has no name:;"; continue; fi
      expected="$expected$want "
      if [ -L "$dir/$want" ] && [ "$dir/$want" -ef "$f" ]; then n_ok=$((n_ok + 1))
      else faults="$faults missing $want;"; fi
    done
    for l in "$dir"/*.md; do
      [ -e "$l" ] || [ -L "$l" ] || continue
      case "$expected" in *" $(basename "$l") "*) ;; *) faults="$faults leftover $(basename "$l");" ;; esac
    done
    if [ -z "$faults" ]; then
      printf '  %-46s %s\n' "$h/agents" "PASS $n_src=$n_ok"
    else
      printf '  %-46s %s\n' "$h/agents" "FAIL $n_src!=$n_ok —$faults"
      bad=$((bad + 1))
    fi
  done
  return "$bad"
}

if [ "$MODE_LINK_AGENTS" = "1" ]; then
  for _h in $AGENT_HARNESSES; do
    [ -d "$ROOT/$_h" ] || continue
    _n="$(link_agents "$_h")" || { printf 'error: could not link %s/agents\n' "$_h" >&2; exit 1; }
    printf '  %-46s %s\n' "$_h/agents" "bound ($_n)"
  done
  exit 0
fi

if [ "$MODE_CHECK_AGENTS" = "1" ]; then
  printf 'check{agent-links}:\n'
  check_agents && exit 0
  printf '  %-46s %s\n' "remedy" "bin/seat/valknut-load.sh --link-agents (then commit; remove a leftover by hand)"
  exit 1
fi

# --check: is the DEPLOYED extension tree what the repo says it is?
#
# This gate exists because of four defects that every other check missed (2026-10-04):
#   1. the deployed ymir-subagents.ts was 12,991 B against a 13,748 B source, so the
#      RUNNING harness was missing the fix that stops a figure being seated with an
#      unfilled brief — and every file listing looked correct
#   2. `constellation-load.test.ts` and `constellation-registry.test.ts` were copied
#      into the live tree on every deploy, because nothing excluded them
#   3. an extension present in BOTH `~/.pi/agent/extensions/` and the project
#      `.pi/extensions/` registers its tools twice; pi refuses the duplicate and no
#      agent can be seated. The no-op stubs exist to prevent exactly this
#   4. the governing doc pointed at both paths at once, so a grep for a module's
#      home returned two answers
#
# A deploy is a COPY. Nothing re-runs the loader on its own, so the only thing that
# can catch a stale deploy is a check that asks. Exit 1 on any failure, so it can sit
# in CI and in the post-merge hook rather than in someone's memory.
# Make Ymir's extensions GLOBAL — loaded in every pi session, from any cwd.
#
# Measured against pi's own loader
# (`dist/core/extensions/loader.js: discoverAndLoadExtensions`): pi's discovery is
#   1. <cwd>/.pi/extensions   2. ~/.pi/agent/extensions   3. settings `extensions[]`
# and `addPaths` skips a path already `seen`, keyed on `path.resolve(p)`. Both (1)
# and (3) yield ABSOLUTE paths for the same files, so the same directory listed in
# user settings is de-duplicated when a session sits inside the repo — one home,
# no double registration. That is what makes this safe where a COPY or a SYMLINK
# would not be (a symlink resolves to a different string and would double-register,
# which is the failure Rule 13 exists to prevent).
#
# Prints `added`, `unchanged`, or `ERROR`.
pi_settings_extension_root() {
  [ -d "$PI_EXT_SRC" ] || return 0
  command -v python3 >/dev/null 2>&1 || { printf 'ERROR'; return 0; }
  [ -d "${HOME}/.pi/agent" ] || mkdir -p "${HOME}/.pi/agent" 2>/dev/null || { printf 'ERROR'; return 0; }

  PI_SETTINGS="$PI_SETTINGS" PI_EXT_SRC="$PI_EXT_SRC" python3 - <<'PY'
import json, os, shutil, sys

settings = os.environ["PI_SETTINGS"]
src = os.environ["PI_EXT_SRC"]

data = {}
if os.path.exists(settings):
    try:
        with open(settings) as handle:
            data = json.load(handle)
    except Exception:
        print("ERROR")
        sys.exit(0)
    if not isinstance(data, dict):
        print("ERROR")
        sys.exit(0)

extensions = data.get("extensions")
if not isinstance(extensions, list):
    extensions = []

# Drop any path entry into some OTHER checkout's extensions tree, then add ours.
# Flags such as `-builtin:mcp` are left exactly as they are.
def is_other_ymir_extensions(entry):
    if not isinstance(entry, str):
        return False
    if entry.startswith("-") or entry.startswith("+"):
        entry = entry[1:]
    if not entry.endswith(".pi/extensions"):
        return False
    expanded = os.path.expanduser(entry)
    return expanded != src and os.path.isdir(expanded)

# De-duplicate the whole array, preserving first-seen order. `kept.append(src)`
# without this guard added a NEW copy on every run: six runs put six identical
# entries in the list, and pi does not de-duplicate its `extensions[]` — so the
# entire extension tree loaded six times, every tool registered six times and
# every extension's console warning printed six times into the TUI.
kept = []
for entry in extensions:
    if is_other_ymir_extensions(entry):
        continue
    if entry in kept:
        continue
    kept.append(entry)
if src not in kept:
    kept.append(src)

if kept == extensions:
    print("unchanged")
    sys.exit(0)

data["extensions"] = kept
if os.path.exists(settings):
    shutil.copy2(settings, settings + ".bak-ymir")
with open(settings, "w") as handle:
    json.dump(data, handle, indent=2)
    handle.write("\n")
print("added")
PY
}

# Does the user settings `extensions` array already name THIS checkout?
pi_settings_extension_root_present() {
  [ -r "$PI_SETTINGS" ] || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  PI_SETTINGS="$PI_SETTINGS" PI_EXT_SRC="$PI_EXT_SRC" python3 - <<'PY' >/dev/null 2>&1
import json, os, sys
try:
    with open(os.environ["PI_SETTINGS"]) as handle:
        data = json.load(handle)
except Exception:
    sys.exit(1)
entries = data.get("extensions") if isinstance(data, dict) else None
if not isinstance(entries, list):
    sys.exit(1)
src = os.environ["PI_EXT_SRC"]
# Exactly one entry for THIS tree: present, and no duplicate of it. A repeated
# entry loads the whole tree again (pi does not de-duplicate), which multiplies
# every extension warning into UI-breaking noise.
sys.exit(0 if entries.count(src) == 1 and len(entries) == len(set(map(str, entries))) else 1)
PY
}

if [ "$MODE_CHECK" = "1" ]; then
  fails=0
  printf 'check{pi-extensions-one-home}:
'
  # THE WORKTREE CASE (2026-10-24). A worktree of the SEATED repository is one
  # home, not two — but only while it carries no copy of its own. A copy is the
  # fault itself (`pi --list-models` inside such a worktree lists eighteen tool
  # conflicts and exits), so it is a FAIL with the exact repair.
  case "$PI_EXT_STATE" in
    shared)
      printf '  %-46s %s\n' "worktree of the seat's repository" "ONE HOME -> $PI_EXT_SERVING"
      printf '  %-46s %s\n' "the worktree carries no second tree" "PASS (sparse: .pi/extensions not checked out)" ;;
    shared-link)
      printf '  %-46s %s\n' "worktree of the seat's repository" "ONE HOME -> $PI_EXT_SERVING"
      printf '  %-46s %s\n' "the worktree carries no second tree" "PASS (symlink — sparse is the shipped shape)" ;;
    shared-copy)
      printf '  %-46s %s\n' "worktree of the seat's repository" "FAIL — it carries its OWN $PI_EXT_SRC"
      printf '  %-46s %s\n' "two load paths, so no seat" "FAIL — git -C $ROOT sparse-checkout set --no-cone '/*' '!/.pi/extensions/'"
      fails=$((fails+2)) ;;
    absent)
      printf '  %-46s %s\n' "project home holds extensions" "FAIL — $PI_EXT_SRC is absent and this is no worktree of the seat"
      fails=$((fails+1)) ;;
  esac
  # A PINNED runtime serves, so the resolver above no longer looks at this tree's own copy — but a linked
  # worktree that carries one is still a second home for a session started inside it (2026-11-11).
  if [ "$PI_EXT_SRC" != "$ROOT/.pi/extensions" ] && [ -d "$ROOT/.pi/extensions" ] && [ ! -L "$ROOT/.pi/extensions" ] \
     && [ "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
          != "$(git -C "$ROOT" rev-parse --path-format=absolute --git-dir 2>/dev/null)" ]; then
    printf '  %-46s %s\n' "the worktree carries no second tree" "FAIL — git -C $ROOT sparse-checkout set --no-cone '/*' '!/.pi/extensions/'"
    fails=$((fails+1))
  fi
  # ROOT AGENTS LOAD THE RUNTIME, NEVER A WORKING TREE (plan 248 P2, RULES/51). Every path pi's root config
  # holds — settings extensions[], the MCP doors, the .ymir-root record — is judged by the one ward. A path into
  # any Ymir checkout that is not the runtime is REFUSED with the remedy named; the fallback to the checkout
  # when nothing is pinned is allowed, and said so.
  # The runtime root is RESOLVED here, never assumed exported (plan 405, F5): `set -u` made an unset
  # YMIR_RUNTIME_ROOT kill --check before it could name a worktree's second home.
  if [ -z "${YMIR_RUNTIME_ROOT:-}" ] && [ -r "$ROOT/bin/seat/runtime-root.sh" ]; then
    # shellcheck disable=SC1091
    . "$ROOT/bin/seat/runtime-root.sh" 2>/dev/null && declare -f ymir_runtime_resolve >/dev/null 2>&1 \
      && ymir_runtime_resolve "$ROOT" 2>/dev/null || true
  fi
  YMIR_RUNTIME_ROOT="${YMIR_RUNTIME_ROOT:-}"; YMIR_RUNTIME_SOURCE="${YMIR_RUNTIME_SOURCE:-checkout}"
  YMIR_RUNTIME_REASON="${YMIR_RUNTIME_REASON:-}"
  if [ -r "$ROOT/bin/seat/runtime-roots.py" ] && command -v python3 >/dev/null 2>&1 && [ -n "$YMIR_RUNTIME_ROOT" ]; then
    if _wt="$(python3 "$ROOT/bin/seat/runtime-roots.py" scan --runtime "$YMIR_RUNTIME_ROOT" \
                --source "$YMIR_RUNTIME_SOURCE" --only pi 2>/dev/null)"; then
      printf '  %-46s %s\n' "pi's root names no working tree" "PASS -> $YMIR_RUNTIME_ROOT ($YMIR_RUNTIME_SOURCE)"
    else
      while IFS= read -r _row; do
        printf '  %-46s %s\n' "pi's root names a working tree" "FAIL — $_row"
      done < <(printf '%s\n' "$_wt" | grep '"working-tree"' | sed 's/^ *"pi",//')
      printf '  %-46s %s\n' "remedy" "bin/seat/runtime-root.sh repoint --only pi  (or bin/seat/harness-extensions-install.sh)"
      fails=$((fails+1))
    fi
    [ "$YMIR_RUNTIME_SOURCE" = "checkout" ] && printf '  %-46s %s\n' "runtime" "NOTE — $YMIR_RUNTIME_REASON"
    unset _wt _row
  fi
  # From here on, the tree that SERVES this session: the seated tree when the
  # worktree is sparse, else this tree's own.
  n_src=0
  for f in "$PI_EXT_SERVING"/*.ts "$PI_EXT_SERVING"/*.js; do [ -e "$f" ] && n_src=$((n_src+1)); done
  { [ "$n_src" -gt 0 ] && printf '  %-46s %s\n' "the serving home holds extensions ($n_src)" "PASS"; } \
    || { [ "$PI_EXT_STATE" = absent ] || { printf '  %-46s %s\n' "the serving home holds extensions" "FAIL"; fails=$((fails+1)); }; }
  dupes=0
  for ext in "$PI_EXT_SERVING"/*; do
    [ -e "$ext" ] || continue
    b=$(basename "$ext")
    case "$b" in node_modules|lib) continue ;; esac
    if [ -e "$PI_EXT_HOME/$b" ]; then
      printf '  %-46s %s\n' "$b" "DUPLICATE — also in the global home; pi would double-register it"
      dupes=$((dupes+1))
    fi
  done
  [ "$dupes" -eq 0 ] && printf '  %-46s %s\n' "no extension in two load paths" "PASS" \
                     || { printf '  %-46s %s\n' "double-registered extensions" "FAIL ($dupes)"; fails=$((fails+1)); }
  pointer="$PI_EXT_HOME/.ymir-root"; vroot=""
  if [ -r "$pointer" ]; then while IFS= read -r line; do [ -n "$line" ] || continue; [ -d "$line/bin" ] && { vroot="$line"; break; }; done <"$pointer"; fi
  if [ -n "$vroot" ]; then printf '  %-46s %s\n' ".ymir-root record" "PASS -> $vroot"
  else printf '  %-46s %s\n' ".ymir-root record" "FAIL — run: bin/seat/valknut-load.sh --pi"; fails=$((fails+1)); fi
  # Global reach: the user settings must name the tree that serves this session, or
  # the extensions load only when a session happens to sit inside the repo — UNLESS the
  # one-home door is seated, which reconciles a bare `pi` at launch (2026-11-11): a seat
  # started in a checkout the settings do not name then loads THAT checkout's tree once
  # instead of two homes. Either answer is one home; neither is a fault.
  if PI_EXT_SRC="$PI_EXT_SERVING" pi_settings_extension_root_present; then
    printf '  %-46s %s\n' "pi settings name the extensions tree" "PASS -> $PI_EXT_SERVING"
  elif [ -x "${HOME}/.pi/agent/bin/pi" ] && grep -q 'pi-door' "${HOME}/.pi/agent/bin/pi" 2>/dev/null; then
    printf '  %-46s %s\n' "pi settings name the extensions tree" "PASS -> reconciled by the one-home door"
  else
    printf '  %-46s %s\n' "pi settings name the extensions tree" "FAIL — run: bin/seat/valknut-load.sh --pi, or seat the door (bin/seat/harness-extensions-install.sh)"; fails=$((fails+1))
  fi
  # ── THE SEAT'S OWN DOOR (plan 283, 2026-11-13) ──────────────────────────────
  # Measured this night: the Allfather's seat printed forty-four `Tool "x" conflicts with …`
  # lines and pi exited before a seat existed ("Couldn't start Brokk"). The cause was not a
  # second tree — both trees were byte-identical — but a SPAWNER that bypassed the house's
  # one-home door: the Electron main process carried no PATH, so the app resolved a bare npm
  # `pi`, which loads the pin from the settings AND this checkout's `.pi/`, and pi does not
  # de-duplicate. The door (`$HOME/.pi/agent/bin/pi`) is the cure, and it is only a cure while
  # every seat actually gets it. These four lines each can fail; the last one PROVES the load.
  _door="${HOME}/.pi/agent/bin/pi"
  if [ -x "$_door" ] && grep -q 'pi-door' "$_door" 2>/dev/null; then
    printf '  %-46s %s\n' "the one-home door is seated" "PASS -> $_door"
  else
    printf '  %-46s %s\n' "the one-home door is seated" "FAIL — run: bin/seat/harness-extensions-install.sh"
    fails=$((fails+1))
  fi
  _first_pi="$(command -v pi 2>/dev/null || true)"
  if [ -n "$_first_pi" ] && [ "$_first_pi" = "$_door" ]; then
    printf '  %-46s %s\n' "pi first on PATH is the door" "PASS -> $_first_pi"
  else
    printf '  %-46s %s\n' "pi first on PATH is the door" "FAIL — ${_first_pi:-nothing} shadows it (a shim before ~/.pi/agent/bin)"
    fails=$((fails+1))
  fi
  if [ -x "$_door" ]; then
    _verdict="$(bash "$_door" --why 2>/dev/null | sed -n 's/^  "\([a-z]*\)",.*/\1/p' | head -1)"
    case "$_verdict" in
      pass|onehome)
        printf '  %-46s %s\n' "the door's verdict in this tree" "PASS -> $_verdict" ;;
      *)
        printf '  %-46s %s\n' "the door's verdict in this tree" "FAIL -> ${_verdict:-no answer from the door}"
        fails=$((fails+1)) ;;
    esac
    # The load itself, in this tree: pi --list-models loads every extension and names any
    # collision on stderr, without a model call. Zero conflict lines is the proof.
    _conflicts="$(cd "$ROOT" && timeout 90 bash "$_door" --list-models 2>&1 >/dev/null | grep -c 'conflicts with' || true)"
    if [ "${_conflicts:-1}" = 0 ]; then
      printf '  %-46s %s\n' "a seat loads extensions once here" "PASS (0 conflicts)"
    else
      _first="$(cd "$ROOT" && timeout 90 bash "$_door" --list-models 2>&1 >/dev/null | grep -m1 'conflicts with' || true)"
      printf '  %-46s %s\n' "a seat loads extensions once here" "FAIL ($_conflicts conflict lines) — ${_first:0:90}"
      fails=$((fails+1))
    fi
    # THE SHAPE THAT ACTUALLY FAILED (2026-11-13): the desktop app spawns `pi … -e <its own
    # permissions extension>` and NO `-ne`, so discovery stays on. The door used to read any
    # `-e` as "the caller owns the set" and pass through to the colliding load. This line
    # holds that reading to account with the app's own argument, not a synthetic one.
    # the desktop app wherever it is (the split, 2026-11-19): this tree, else its own home; absent = the check skips
    _perm="$ROOT/apps/sessrumnir/resources/pi-desktop-permissions.ts"
    [ -r "$_perm" ] || _perm="$(bash "$ROOT/bin/apps/app-path.sh" sessrumnir 2>/dev/null)/resources/pi-desktop-permissions.ts"
    if [ -r "$_perm" ]; then
      _c2="$(cd "$ROOT" && timeout 90 bash "$_door" --list-models -e "$_perm" 2>&1 >/dev/null | grep -c 'conflicts with' || true)"
      if [ "${_c2:-1}" = 0 ]; then
        printf '  %-46s %s\n' "a seat that adds its own -e still loads once" "PASS (0 conflicts)"
      else
        printf '  %-46s %s\n' "a seat that adds its own -e still loads once" "FAIL ($_c2 conflicts) — the door passes a lone -e through; it must only pass -ne through"
        fails=$((fails+1))
      fi
    fi
  fi
  printf 'check{agent-links}:\n'
  check_agents || fails=$((fails+$?))
  printf 'check{pi-extension-check}:
'
  if [ "$fails" -eq 0 ]; then
    printf '  %-46s %s\n' "valknut-load --check" "PASS"
    exit 0
  fi
  printf '  %-46s %s\n' "valknut-load --check" "FAIL ($fails) — run: bin/seat/valknut-load.sh --pi"
  exit 1
fi

# --install: seat the post-merge hook, so a MERGE rebinds the surfaces. A merged
# extension fix otherwise sits in the repo while the RUNNING harness keeps the
# code it loaded — which is exactly how a hand-copy became necessary 2026-09-23.
if [ "$MODE_INSTALL" = "1" ]; then
  # Ask git for the hooks dir: in a worktree `.git` is a FILE, and the shared
  # hooks live in the MAIN repo — the same reason a fix must be installed from
  # wherever git says, not from the caller's tree.
  hooksdir="$(git -C "$ROOT" rev-parse --git-path hooks 2>/dev/null)"
  case "$hooksdir" in /*) ;; "") hooksdir="" ;; *) hooksdir="$ROOT/$hooksdir" ;; esac
  if [ -n "$hooksdir" ] && [ -d "$hooksdir" ]; then
    h="$hooksdir/post-merge"
    main_root="$(cd "$(dirname "$(git -C "$ROOT" rev-parse --git-common-dir 2>/dev/null)")" 2>/dev/null && pwd)"
    [ -n "$main_root" ] || main_root="$ROOT"
    cat >"$h" <<HOOK
#!/usr/bin/env bash
# post-merge — rebind the harness surfaces after a merge. Installed by
# bin/seat/valknut-load.sh --install. A merge pulls new agents, skills and Pi
# extensions into the tree; the harnesses load them from their OWN homes, so the
# bind must run or a merged fix stays invisible to the running session.
set -u
[ -x "$main_root/bin/seat/valknut-load.sh" ] && "$main_root/bin/seat/valknut-load.sh" --all --global >/dev/null 2>&1 || true
HOOK
    chmod +x "$h"
    printf 'valknut-load[1]{hook,path,state}:\n  "post-merge","%s","installed"\n' "$h"
  else
    printf 'valknut-load[1]{hook,state}:\n  "post-merge","skipped — no hooks dir (not a git checkout)"\n'
  fi
  exit 0
fi

[ $((MODE_OPENCODE + MODE_PI + MODE_HERMES + MODE_STATUS)) -eq 0 ] && { MODE_OPENCODE=1; MODE_PI=1; }

if [ ! -d "$AGENTS" ]; then
  printf 'error: agents dir not found: %s\nhelp: expected .agents/agents/ inside %s\n' "$AGENTS" "$ROOT"
  exit 1
fi

# ── machine config, rendered from its example ────────────────────────────────
# opencode.json and .pi/mcp-adapter.json must contain ABSOLUTE paths, so they cannot be
# tracked — a tracked copy would hand every operator the previous one's home.
# They are rendered from the shipped *.example with the real $HOME and root.
#
# TWO WRITERS touch opencode.json: this loader, and `bin/fleet/agents-config.sh apply`
# (which owns the ROSTER — providers and per-agent models, from
# config/agents.yaml). A blind render here DELETED the roster's work: the Apodex
# provider lived only in the live file and vanished on the next loader run. So
# this merges and never overwrites: missing keys are added, existing ones are
# left alone, and the skills tree is ensured. A live value is never lost, from
# either writer. Seeding happens only when the target is absent.
#
# Returns one of: seeded | merged(<what>) | unchanged | kept | absent.
config_out() {  # <rendered-json-or-text> <target>
  local ex=$1 out=$2
  [ -r "$ex" ] || { printf 'absent'; return 0; }
  python3 - "$ex" "$out" "${YMIR_HOME_RESOLVED:-}" "$ROOT" <<'PY'
import json, os, sys

ex, out, home, root = sys.argv[1:5]
raw = open(ex).read().replace("__YMIR_ROOT__", root)
# An unresolved home is a refusal: never write the placeholder, never guess a path (never $HOME).
if "__YMIR_HOME__" in raw:
    if not home:
        print("ERROR refused: home unresolved (set YMIR_HOME or run the installer)")
        print("valknut-load: the home is unresolved; refusing to write __YMIR_HOME__ into " + out, file=sys.stderr)
        raise SystemExit
    raw = raw.replace("__YMIR_HOME__", home)

def write(text):
    with open(out, "w") as fh:
        fh.write(text)

try:
    want = json.loads(raw)
except Exception:
    # Not JSON (or not yet): seed a missing file, but never overwrite a live one.
    if os.path.exists(out):
        print("kept")
    else:
        write(raw); print("seeded")
    raise SystemExit

if not os.path.exists(out):
    write(json.dumps(want, indent=2) + "\n"); print("seeded"); raise SystemExit

cur = json.load(open(out))
added = []

def merge(cur, want, path=""):
    for k, v in want.items():
        if k not in cur:
            cur[k] = v; added.append(path + k)
        elif isinstance(v, dict) and isinstance(cur[k], dict):
            merge(cur[k], v, path + k + ".")

merge(cur, want)

# This loader's own contract: the ONE skills tree must stay reachable.
paths = cur.setdefault("skills", {}).setdefault("paths", [])
if ".agents/skills" not in paths:
    paths.append(".agents/skills"); added.append("skills.paths")

if not added:
    print("unchanged"); raise SystemExit
write(json.dumps(cur, indent=2) + "\n")
print("merged(%s)" % ",".join(added[:4]))
PY
}

declare -a T P S
add() { T+=("$1"); P+=("$2"); S+=("$3"); }

# ── the deployed-extension root record ───────────────────────────────────────
# The extensions are DEPLOYED into ${HOME}/.pi/agent/extensions/, and walking up
# from there reaches ${HOME}/.pi — a directory that holds no bin/. So a deployed
# copy that exec'd `${root}/bin/…` exec'd a path that does not exist, and the
# failure was silent: the Gná arm child died with 127 before its first poll, no
# state/.watch.heartbeat was ever written, and the watch was dead while every
# file listing looked correct. The root is therefore RECORDED beside the deployed
# files and read back by .pi/extensions/lib/ymir-home.ts.
#
# One absolute root per line, most recent first, deduped, capped. A root that no
# longer exists (a merged-and-removed Yggdrasil worktree, an uninstalled npm
# prefix) is skipped by the reader, so deploying from a worktree never strands a
# machine on a dead path. Prints `recorded` when the file changed, `unchanged`
# when it did not.
# Is this checkout a LINKED worktree (git worktree / Yggdrasil)? The one test git
# itself offers: in a linked worktree `--git-common-dir` names the main repo's git
# directory while `--git-dir` names this worktree's own, so the two differ. In a
# normal checkout they are the same path.
is_linked_worktree() {  # <path>
  local p=${1:-.} common own
  common="$(git -C "$p" rev-parse --git-common-dir 2>/dev/null)" || return 1
  own="$(git -C "$p" rev-parse --git-dir 2>/dev/null)" || return 1
  [ -n "$common" ] && [ -n "$own" ] || return 1
  [ "$(CDPATH='' cd "$p" && CDPATH='' cd "$common" 2>/dev/null && pwd -P)" \
    = "$(CDPATH='' cd "$p" && CDPATH='' cd "$own" 2>/dev/null && pwd -P)" ] && return 1
  return 0
}

# Records THIS checkout's root in ~/.pi/agent/extensions/.ymir-root so the deployed
# extensions can find their bin/ from anywhere (pi discovers the extension files by
# absolute path; the root is not otherwise knowable from inside them).
ymir_root_record() {
  local pointer="$PI_EXT_HOME/.ymir-root" tmp line
  [ -d "$PI_EXT_HOME" ] || return 0
  # A LINKED WORKTREE IS NEVER A ROOT. Measured 2026-11-10: `--pi` run from a
  # .yggdrasil/ worktree recorded that transient path as the third root, and the
  # deployed extensions then resolved bin/ through a directory that dies with the
  # errand. `git rev-parse --git-common-dir` differs from `--git-dir` exactly when
  # this checkout is a linked worktree (git worktree / Yggdrasil), so that is the
  # test — the path is pruned rather than recorded, and the real root keeps serving.
  if [ "$YMIR_RUNTIME_SOURCE" != "pinned" ] && { is_linked_worktree "$ROOT" || case "$ROOT" in */.yggdrasil/*|*/.yggdrasil) true ;; *) false ;; esac; }; then
    printf 'not-recorded'
    return 0
  fi
  tmp="$(mktemp 2>/dev/null)" || return 0
  # The PINNED runtime is the root the deployed extensions resolve first (plan 248 P2): a root agent loads
  # the runtime, so its bin/ is the runtime's too. The checkout this ran from is recorded only when nothing
  # is pinned. The RELEASE is recorded, never the pin's own path: a flip re-points this record, and nothing a
  # harness reads carries a symlinked route to the same tree (see bin/seat/runtime-roots.py).
  if [ "$YMIR_RUNTIME_SOURCE" = "pinned" ] && [ -x "$YMIR_RUNTIME_ROOT/bin/pi/syn-watch-arm.sh" ]; then
    printf '%s\n' "$YMIR_RUNTIME_ROOT" >"$tmp"
  else
    printf '%s\n' "$ROOT" >"$tmp"
  fi
  # PRUNE DEAD ROOTS. Measured 2026-10-04: `.ymir-root` carried FOUR roots and TWO of them were
  # `.yggdrasil/` worktrees that no longer exist. Every resolver that reads this file asks "the
  # first recorded root that really holds bin/pi/syn-watch-arm.sh", so a worktree that survives here
  # after it is deleted from disk will eventually be picked — and every door an extension calls
  # through it fails at 127. This list is a cache of places that USED to be real; a cache of dead
  # places is worse than no cache. A LINKED WORKTREE is pruned even while it still exists, because
  # a root is a home and a worktree is an errand.
  if [ -r "$pointer" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      [ "$line" = "$ROOT" ] && continue
      # pinned: the runtime is THE root; another checkout kept here is a working tree a root agent would load
      [ "$YMIR_RUNTIME_SOURCE" = "pinned" ] && continue
      grep -qxF -- "$line" "$tmp" 2>/dev/null && continue
      # keep a root only while it still IS a root
      [ -x "$line/bin/pi/syn-watch-arm.sh" ] || continue
      is_linked_worktree "$line" && continue
      case "$line" in */.yggdrasil/*|*/.yggdrasil) continue ;; esac
      printf '%s\n' "$line" >>"$tmp"
    done <"$pointer"
  fi
  if [ "$(wc -l <"$tmp" | tr -d ' ')" -gt 8 ]; then
    head -n 8 "$tmp" >"$tmp.cap" && mv "$tmp.cap" "$tmp"
  fi
  if [ -r "$pointer" ] && cmp -s "$tmp" "$pointer"; then
    rm -f "$tmp"; printf 'unchanged'; return 0
  fi
  mv "$tmp" "$pointer" && printf 'recorded'
}

# The first recorded root that really holds bin/pi/syn-watch-arm.sh, or nothing.
ymir_root_verified() {
  local pointer="$PI_EXT_HOME/.ymir-root" line
  [ -r "$pointer" ] || return 0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    [ -x "$line/bin/pi/syn-watch-arm.sh" ] && { printf '%s' "$line"; return 0; }
  done <"$pointer"
}

link_agent_dir() {  # <target-dir> <rel-prefix>
  local target=$1 prefix=$2 made=0
  mkdir -p "$target" || return 1
  local f base
  for f in "$AGENTS"/*.md; do
    [ -e "$f" ] || continue
    base=$(basename "$f")
    ln -sfn "${prefix}/${base}" "$target/$base" 2>/dev/null || return 1
    made=$((made + 1))
  done
  printf '%s' "$made"
}

# Skills are ONE tree (`.agents/skills/`). Each harness reaches it its own way:
#   opencode — `skills.paths: [".agents/skills"]` in opencode.json (rendered below)
#   pi       — discovery, natively: it walks up from the cwd looking for
#              `.agents/skills` (and `~/.agents/skills`), so it needs NO link,
#              and a second root under `.pi/` would only invite double-loading
#   codex · cursor — project skills live under the harness dir, so each
#              gets `<harness>/skills -> ../.agents/skills`
#   claude   — NOT linked (2026-11-11, plan 248 P3b): its root carries the one
#              `ymir` skill, whose index names every skill by path
link_skills() {  # <harness-dir>  → binds <harness-dir>/skills
  local dir=$1
  [ -d "$dir" ] || return 1
  ln -sfn ../.agents/skills "$dir/skills" 2>/dev/null || return 1
  printf 'bound'
}

if [ "$MODE_STATUS" = 1 ]; then
  [ -d "$OC_LOCAL" ] && add opencode "$OC_LOCAL" "$(ls "$OC_LOCAL"/*.md 2>/dev/null | wc -l | tr -d ' ') files" || add opencode "$OC_LOCAL" absent
  [ -d "$PI_LOCAL" ] && add pi-local "$PI_LOCAL" "$(ls "$PI_LOCAL"/*.md 2>/dev/null | wc -l | tr -d ' ') links" || add pi-local "$PI_LOCAL" absent
  [ -d "$PI_GLOBAL" ] && add pi-global "$PI_GLOBAL" "$(ls "$PI_GLOBAL"/*.md 2>/dev/null | wc -l | tr -d ' ') links" || add pi-global "$PI_GLOBAL" absent
  add agents-source "$AGENTS" "$(ls "$AGENTS"/*.md 2>/dev/null | wc -l | tr -d ' ') files"
  add opencode-skills "$SKILLS" "$(grep -q '\.agents/skills' "$ROOT/opencode.json" 2>/dev/null && printf 'via skills.paths' || printf 'absent')"
  add pi-skills "$SKILLS" "native discovery (walks up to .agents/skills)"
  # The root the DEPLOYED extensions read (`.ymir-root`). A stale or absent record
  # means every `${root}/bin/…` they exec is a path that does not exist: the arm
  # dies at 127 and the watch is silently dead, so this is a checked row.
  vroot="$(ymir_root_verified)"
  if [ -n "$vroot" ]; then
    add pi-ext-root "$PI_EXT_HOME/.ymir-root" "deployed extensions resolve to $vroot"
  else
    add pi-ext-root "$PI_EXT_HOME/.ymir-root" "ERROR no recorded root holds bin/pi/syn-watch-arm.sh — deployed extensions cannot find their bin/ (run: bin/seat/valknut-load.sh --pi)"
  fi
  for hd in .codex .cursor; do
    [ -d "$ROOT/$hd" ] || continue
    [ -L "$ROOT/$hd/skills" ] && add "$hd-skills" "$ROOT/$hd/skills" linked || add "$hd-skills" "$ROOT/$hd/skills" absent
  done
  # Claude's skills come from its ROOT (the one `ymir` skill), never a repo link (plan 248 P3b)
  if [ -L "$ROOT/.claude/skills" ]; then
    add .claude-skills "$ROOT/.claude/skills" "ERROR a repo link doubles the root ymir skill — bin/seat/valknut-load.sh retires it"
  else
    add .claude-skills "$HOME/.claude/skills/ymir" "$([ -L "$HOME/.claude/skills/ymir" ] && printf 'root ymir skill' || printf 'root ymir skill absent — bin/agents/skill-index.sh --root')"
  fi
fi

if [ "$MODE_OPENCODE" = 1 ]; then
  add opencode-config "$ROOT/opencode.json" "$(config_out "$ROOT/opencode.json.example" "$ROOT/opencode.json")"
  # OpenCode reads `.opencode/agents/` (PLURAL). The singular `.opencode/agent/`
  # was never read by the harness at all — twenty correct symlinks in a directory
  # no loader opens, which is why only the agents declared by hand in
  # opencode.json ever appeared. Migrate a legacy singular dir forward so an old
  # home heals instead of silently keeping its agents invisible.
  if [ -d "$ROOT/.opencode/agent" ] && [ ! -e "$ROOT/.opencode/agents" ]; then
    mv "$ROOT/.opencode/agent" "$ROOT/.opencode/agents" 2>/dev/null \
      && add opencode-migrate "$ROOT/.opencode/agents" "legacy .opencode/agent/ moved to .opencode/agents/" \
      || add opencode-migrate "$ROOT/.opencode/agents" "ERROR could not migrate"
  fi
  # Count what is bound here; the binding itself happens further down, after
  # `link_agents` is defined (this block runs before that definition).
  if [ -d "$OC_LOCAL" ]; then
    n=$(ls "$OC_LOCAL"/*.md 2>/dev/null | wc -l | tr -d ' ')
    add opencode "$OC_LOCAL" "native ($n agents)"
  else
    add opencode "$OC_LOCAL" "ERROR absent"
  fi
  # The skills tree reaches opencode through its config, not a link.
  if [ -f "$ROOT/opencode.json" ] && grep -q '\.agents/skills' "$ROOT/opencode.json"; then
    add opencode-skills "$SKILLS" "via skills.paths"
  else
    add opencode-skills "$SKILLS" "ERROR not in opencode.json"
  fi
fi

if [ "$MODE_HERMES" = 1 ]; then
  # Hermes is a first-class harness (2026-11-03): it wears the same packets and skills.
  # The seat's OWN lines are printed, success or failure (plan 317 slice 4): until 2026-11-18 its output
  # went to /dev/null and every failure — a config that did not parse, a missing PyYAML — read as
  # "not installed". Only a host with no `hermes` binary is a skip.
  if [ -x "$ROOT/bin/seat/hermes-seat.sh" ]; then
    if ! command -v hermes >/dev/null 2>&1; then
      printf 'hermes: not installed on this seat — skipped\n'
    else
      _hs_out="$("$ROOT/bin/seat/hermes-seat.sh" 2>&1)"; _hs_rc=$?
      printf '%s\n' "$_hs_out" | sed 's/^/hermes: /'
      [ "$_hs_rc" -eq 0 ] || printf 'hermes: the seat FAILED (exit %s) — the lines above are its own words\n' "$_hs_rc"
      unset _hs_out _hs_rc
    fi
  fi
fi

if [ "$MODE_PI" = 1 ]; then
  add pi-mcp "$ROOT/.pi/mcp-adapter.json" "$(config_out "$ROOT/.pi/mcp-adapter.json.example" "$ROOT/.pi/mcp-adapter.json")"
  n=$(link_agent_dir "$PI_LOCAL" "../../.agents/agents") && add pi-local "$PI_LOCAL" "bound ($n links)" || add pi-local "$PI_LOCAL" "ERROR"
  if [ "$MODE_GLOBAL" = 1 ]; then
    g=$(link_agent_dir "$PI_GLOBAL" "$AGENTS") && add pi-global "$PI_GLOBAL" "bound ($g links)" || add pi-global "$PI_GLOBAL" "ERROR"
  fi
  # Deploy the shared extensions into their single home. Copy, not link: a
  # broken link would silently disable a tool, and pi reads the file directly.
  # Idempotent — identical files are left untouched.
  # The CONTRACT, deployed globally: pi reads an AGENTS.md from its agent home in
  # every session, whatever the workspace. Without this, Sessrumnir (or any pi
  # session) started in another project loads THAT project's rules and knows
  # nothing of Ymir - no Brokk, no laws, no lore. Symlink, so the tree stays the
  # single source and an update is picked up with no re-install.
  #
  # A Yggdrasil worktree is REMOVED by `yggdrasil.sh cleanup`, so a contract
  # symlink into one leaves every later session with no AGENTS.md at all — the
  # same transient-root failure the `.ymir-root` record exists to avoid. A deploy
  # from a worktree therefore repoints the contract only when the current target
  # is already gone.
  if [ -d "$HOME/.pi/agent" ]; then
    contract="$HOME/.pi/agent/AGENTS.md"
    # The seat render OWNS this file on a seated machine (bin/seat/seat-surface.sh): it
    # writes the seat's own name above the SAME contract text into AGENTS.seat.md. Both
    # writers used to point AGENTS.md at their own target and the last one won — so a
    # `valknut-load --all` after a render silently erased the machine's name, which is
    # the very thing every machine was promised (2026-11-03). The seat file wins.
    seat_contract="$HOME/.pi/agent/AGENTS.seat.md"
    if [ -r "$seat_contract" ]; then
      ln -sfn "$seat_contract" "$contract" 2>/dev/null \
        && add pi-global-contract "$contract" "the seat render — names this machine's agent" \
        || add pi-global-contract "$contract" "ERROR"
    elif [ -e "$contract" ]; then
      case "$ROOT" in
        */.yggdrasil/*) add pi-global-contract "$contract" "kept — a worktree deploy never repoints a live contract" ;;
        *) ln -sfn "$ROOT/AGENTS.md" "$contract" 2>/dev/null \
             && add pi-global-contract "$contract" "the Ymir contract, loaded in every pi session" \
             || add pi-global-contract "$contract" "ERROR" ;;
      esac
    else
      ln -sfn "$ROOT/AGENTS.md" "$contract" 2>/dev/null \
        && add pi-global-contract "$contract" "the Ymir contract, loaded in every pi session" \
        || add pi-global-contract "$contract" "ERROR"
    fi
  fi

  if [ -d "$PI_EXT_SRC" ]; then
    mkdir -p "$PI_EXT_HOME" 2>/dev/null
    # ONE home. The project tree IS the home; the global tree must hold NO Ymir
    # extension, or pi loads each one twice and refuses to seat. Remove any global
    # file or folder that shares a name with a project extension (a flat `ro.ts`
    # beside a project `ro/` counts), keeping the .ymir-root record beside them.
    pruned=0
    for ext in "$PI_EXT_SRC"/*; do
      [ -e "$ext" ] || continue
      b=$(basename "$ext")
      [ "$b" = "node_modules" ] && continue
      if [ -e "$PI_EXT_HOME/$b" ]; then rm -rf "$PI_EXT_HOME/$b" && pruned=$((pruned+1)); fi
    done
    for stale in "$PI_EXT_HOME"/*.ts "$PI_EXT_HOME"/*.js "$PI_EXT_HOME"/*.mjs; do
      [ -e "$stale" ] || continue
      b=$(basename "$stale"); stem="${b%.*}"
      if [ -e "$PI_EXT_SRC/$b" ] || [ -e "$PI_EXT_SRC/$stem" ]; then rm -f "$stale" && pruned=$((pruned+1)); fi
    done
    for d in "$PI_EXT_HOME"/*/; do
      [ -d "$d" ] || continue
      b=$(basename "$d"); stem="${b%.*}"
      if [ -e "$PI_EXT_SRC/$b" ] || [ -e "$PI_EXT_SRC/$stem" ]; then rm -rf "$d" && pruned=$((pruned+1)); fi
    done
    [ "$pruned" -gt 0 ] && add pi-ext-prune "$PI_EXT_HOME" "$pruned removed (one home — a duplicate would double-register)"
    add pi-extensions "$PI_EXT_SRC" "one tree — the project home (nothing deployed)"
    add pi-ext-root "$PI_EXT_HOME/.ymir-root" "$(ymir_root_record) -> $ROOT"
    # The seat's own name. One source (hodd/identity/seats.yaml), one artefact per
    # seat; a host with no identity line fails loudly rather than inherit "Brokk".
    if [ -x "$ROOT/bin/agents/seat-identity.sh" ]; then
      add seat-identity "$PI_EXT_HOME/.ymir-seat" "$("$ROOT/bin/agents/seat-identity.sh" --install "${YMIR_HOST:-$(hostname -s)}" 2>&1 | tail -1)"
    fi

    # GLOBAL REACH, ONE HOME. The project tree is still the only home; the user
    # settings `extensions` array names it so pi loads it from ANY cwd. Pi
    # de-duplicates on the resolved path, so a session inside the repo loads it
    # once (see pi_settings_extension_root above for the measured evidence).
    case "$(pi_settings_extension_root)" in
      added)     add pi-ext-global "$PI_SETTINGS" "extensions[] += $PI_EXT_SRC (loaded in every pi session)" ;;
      unchanged) add pi-ext-global "$PI_SETTINGS" "already names $PI_EXT_SRC" ;;
      *)         add pi-ext-global "$PI_SETTINGS" "ERROR could not be written" ;;
    esac
  fi
fi

if [ "$MODE_STATUS" = 0 ]; then
  # Skills for the CLIs whose project scope is their own directory. Pi needs no
  # link (it discovers `.agents/skills` by walking up); opencode reaches that
  # tree through `skills.paths`. claude, codex and cursor each get one link, so
  # all of them read the ONE skills tree.
  #
  # Appended 2026-11-11 (plan 248 P3b, RULES/51 + RULES/02): Claude is NOT linked any
  # more. Its root already carries the ONE `ymir` skill (~/.claude/skills/ymir, seated by
  # bin/agents/skill-index.sh --root), so a repo-local `.claude/skills` link made a
  # session inside the checkout list all the shipped skills a second time. A leftover
  # link of exactly that shape is removed; anything else there is left untouched.
  linked=""
  for hd in .codex .cursor; do
    [ -d "$ROOT/$hd" ] || continue
    link_skills "$ROOT/$hd" >/dev/null 2>&1 && linked="$linked $hd"
  done
  [ -n "$linked" ] && add harness-skills "$SKILLS" "linked into:$linked"
  if [ -L "$ROOT/.claude/skills" ] && [ "$(readlink "$ROOT/.claude/skills")" = "../.agents/skills" ]; then
    rm -f "$ROOT/.claude/skills" && add claude-skills "$ROOT/.claude/skills" "retired — the root ymir skill serves Claude (plan 248)"
  fi

  # …and AGENTS for the same harnesses, plus opencode, so every tool loads every
  # agent — never a hand-made subset. (.pi is bound with --pi above, and here.)
  for hd in $AGENT_HARNESSES; do
    [ -d "$ROOT/$hd" ] || continue
    n=$(link_agents "$hd") || n=0
    add "${hd#.}-agents" "$ROOT/$hd/agents" "bound ($n)"
  done
fi

printf 'loaders[%s]{tool,path,status}:\n' "${#T[@]}"
for i in "${!T[@]}"; do
  printf '  "%s","%s","%s"\n' "${T[$i]}" "${P[$i]}" "${S[$i]}"
done
printf 'help[1]: run `bin/seat/valknut-load.sh --status` to inspect bindings\n'
