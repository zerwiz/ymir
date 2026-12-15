#!/usr/bin/env bash
# harness-extensions-install.sh — every harness gets the house's extensions and packages, on install AND on update.
#
#   bin/seat/harness-extensions-install.sh            sync every harness present on this host
#   bin/seat/harness-extensions-install.sh --check     report per harness: current · stale · absent · skip
#   … [--check] --only claude   judge or sync the Claude section alone (Eir's claudehooks surface: the other
#                               harnesses, their package installs and their own doors are not waited on)
#
# WHY (RULES/13, 2026-11-02; his word: *"all extentons and packets to all harnesses must come on uptaaes"*).
# Measured that day: the extensions lived only in the checkout, so an agent booted anywhere else had none;
# OpenCode's global AGENTS.md was three weeks stale; and nothing but Pi and OpenCode was refreshed by an update
# at all. A user's agent therefore drifts from the house the moment they pull.
#
# WHAT IT DOES, per harness, from the descriptors in `.agents/harnesses/`:
#   pi        the settings `extensions[]` entry → the PINNED runtime's tree (bin/seat/valknut-load.sh --global),
#             the one-home door (bin/seat/pi-door.sh) seated as ~/.pi/agent/bin/pi, and the pi ROOT SET:
#             the npm packages named once in .agents/harnesses/pi.yaml + ro · todo · open-editor (bin/pi/pi-ensure.sh)
#   roots     every harness root config: a path into a working tree is re-pointed at the runtime (install)
#             or refused with the remedy (--check) — bin/seat/runtime-root.sh, plan 248 P2
#   opencode  the plugin set copied into ~/.config/opencode/plugins
#   claude    the hook scripts into ~/.claude/hooks  (the JSON wiring is NAMED, never merged blind)
#   codex     hooks.json and the skills links under ~/.codex
#   cursor    the rules into ~/.cursor/rules
#   every root  the ONE `ymir` skill (~/.agents/skills/ymir, ~/.claude/skills/ymir) over an unscanned store (plan 248 P3b)
#   hermes    the seat (bin/seat/hermes-seat.sh): the doors by the pin, the skills shelf, the worker script
# A harness that is not installed is a clean SKIP with its reason, never a failure (RULES/25).
set -uo pipefail

_d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$_d" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)"
TREE_ROOT="$ROOT"   # the checkout this ran from, before the pin wins (its CLAUDE.md is excluded below)

# A PINNED runtime wins over the working tree (RULES/02 §7): the extensions a harness loads must be the
# ones a deployment proved, not whatever branch an agent left checked out.
# The home is asked of the ONE resolver (Rule 07), never read out of the environment here.
if [ -r "$ROOT/bin/vault/hoard-lib.sh" ]; then
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
fi
_pin=""
[ -r "$ROOT/bin/pi/arm-pin-lib.sh" ] && . "$ROOT/bin/pi/arm-pin-lib.sh" 2>/dev/null && arm_pin_dir _pin
if [ -n "$_pin" ] && [ -d "$_pin/.git" ]; then
  ROOT="$_pin"
fi
unset _pin

mode="install"; ONLY=""
usage_line='help: harness-extensions-install.sh [--check] [--only claude]'
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) awk 'NR>1 && /^#/{sub(/^# ?/,""); print; next} NR>1{exit}' "$0"; exit 0 ;;
    --check|check) mode="check" ;;
    ""|install|--install) ;;
    --only) [ "${2:-}" = claude ] || { printf 'error: --only takes claude\n%s\n' "$usage_line" >&2; exit 2; }; ONLY="$2"; shift ;;
    *) printf 'error: unknown action %s\n%s\n' "$1" "$usage_line" >&2; exit 2 ;;
  esac
  shift
done
want() { [ -z "$ONLY" ] || [ "$ONLY" = "$1" ]; }  # <section> -> 0 when this run owes it
mode_is_check=0; [ "$mode" = check ] && mode_is_check=1

say() { printf '%s\n' "$*"; }
changed=0; stale=0; absent=0

# THE HOUSE MUST BE VISIBLE (2026-12-12): a harness with no `ymir` skill cannot find anything the house
# has, so on --check its row says `absent` — never `current`, whatever else about it matches.
NO_SKILL=""
if [ "$mode_is_check" = 1 ] && grep -q -- '--harness-skills' "$ROOT/bin/agents/skill-index.sh" 2>/dev/null; then
  NO_SKILL="$(bash "$ROOT/bin/agents/skill-index.sh" --harness-skills 2>/dev/null | awk -F'\t' '$2=="absent" { print $1 "\t" $3 }')"
fi
no_skill() {  # <harness> -> 0 and an `absent` row when that harness has no ymir skill
  local p
  p="$(printf '%s\n' "$NO_SKILL" | awk -F'\t' -v h="$1" '$1==h { print $2; exit }')"
  [ -n "$p" ] || return 1
  say "  \"$1\",\"absent\",\"no ymir skill at $p — bin/agents/skill-index.sh --root\""; stale=$((stale+1))
}

copy_tree() {  # <src-dir> <dst-dir> <label> — copy only what differs, keep one .bak of anything replaced
  local src=$1 dst=$2 label=$3 n=0
  [ -d "$src" ] || return 0
  mkdir -p "$dst" 2>/dev/null || { say "  \"$label\",\"skip\",\"$dst is not writable\""; return 0; }
  while IFS= read -r f; do
    case "$f" in */node_modules/*|*/__pycache__/*|*.pyc) continue ;; esac
    rel=${f#"$src"/}
    target="$dst/$rel"
    if [ -f "$target" ] && cmp -s "$f" "$target"; then continue; fi
    if [ "$mode" = "check" ]; then
      say "  \"$label\",\"stale\",\"$rel differs from the tree\""; stale=$((stale+1)); return 1
    fi
    mkdir -p "$(dirname "$target")"
    [ -f "$target" ] && cp -p "$target" "$target.bak-$(date -u +%Y%m%d-%H%M%S)" 2>/dev/null
    cp -p "$f" "$target" && n=$((n+1))
  done < <(find "$src" -type f 2>/dev/null)
  [ "$n" -gt 0 ] && { say "  \"$label\",\"synced\",\"$n file(s) into $dst\""; changed=$((changed+1)); }
  return 0
}

printf 'harness_extensions[%s]{harness,state,detail}:\n' 7

# ── pi: the settings entry that makes the extensions load from any directory, and
#        the DOOR that keeps a seat started by hand to ONE home (2026-11-11) ──────
# pi's loader takes `<cwd>/.pi/extensions` AND every directory the settings name, and
# de-duplicates on the resolved path alone — so a hand-started `pi` in one checkout
# while the settings name another loaded 44 colliding extensions and refused them all
# (RULES/13). bin/seat/pi-door.sh is installed as `pi`, first on PATH, and hands such a
# launch one home; everywhere else it hands the launch through untouched.
PI_DOOR_DST="$HOME/.pi/agent/bin/pi"
pi_door_state() {
  [ -f "$ROOT/bin/seat/pi-door.sh" ] && [ -x "$PI_DOOR_DST" ] || { printf 'absent'; return 0; }
  cmp -s "$ROOT/bin/seat/pi-door.sh" "$PI_DOOR_DST" && printf 'current' || printf 'stale'
}
pi_door_seat() {
  mkdir -p "$HOME/.pi/agent/bin" 2>/dev/null || return 1
  cp -p "$ROOT/bin/seat/pi-door.sh" "$PI_DOOR_DST" 2>/dev/null || return 1
  chmod 0755 "$PI_DOOR_DST"
}

# The door must WIN on PATH, not merely exist: measured 2026-11-12, `which -a pi` named the npm and mise
# copies first, so a hand-started pi bypassed the door. One marked block, written to the profile the
# operator's shell reads AND to its interactive rc (which runs later and re-prepends), puts the door's
# directory first. YMIR_PI_DOOR_PATH=print writes nothing and prints the exact block instead.
PI_DOOR_MARK="# >>> ymir pi door >>>"; PI_DOOR_MARK_END="# <<< ymir pi door <<<"
# 2026-11-19: a one-time prepend is not enough. mise's activate hook rewrites PATH at EVERY prompt and
# put its own pi install ahead of the door (measured: `which -a pi` named mise's install first and the door
# third, and `pi` in ~/ymir loaded two extension trees and refused both). The block now defines one
# function that moves the door to the front (and drops its duplicates), runs it once, and hangs it LAST on
# the prompt hook (bash PROMPT_COMMAND, zsh precmd_functions), so it runs after mise's own hook every time.
# The second line is the version mark: a block without it is stale and is replaced, marker to marker.
PI_DOOR_VERSION="# ymir pi door v2 — re-asserted after every prompt"
pi_door_block() {
  printf '%s\n' "$PI_DOOR_MARK" "$PI_DOOR_VERSION" \
    '_ymir_pi_door() { local d="$HOME/.pi/agent/bin" p; case ":$PATH:" in ":$d:"*) return 0 ;; esac; p=":$PATH:"; p="${p//:$d:/:}"; p="${p#:}"; p="${p%:}"; export PATH="$d${p:+:$p}"; hash -r 2>/dev/null; return 0; }' \
    '_ymir_pi_door' \
    'if [ -n "${BASH_VERSION:-}" ]; then case ";${PROMPT_COMMAND:-};" in *";_ymir_pi_door;"*) ;; *) PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND;}_ymir_pi_door" ;; esac' \
    'elif [ -n "${ZSH_VERSION:-}" ]; then typeset -ga precmd_functions; precmd_functions=(${precmd_functions:#_ymir_pi_door} _ymir_pi_door); fi' \
    "$PI_DOOR_MARK_END"
}
pi_door_files() {  # the profile and rc files this operator's shell reads
  case "${SHELL##*/}" in
    zsh) printf '%s\n' "$HOME/.zprofile" "$HOME/.zshrc" ;;
    # bash -l reads the FIRST of ~/.bash_profile, ~/.bash_login, ~/.profile and never the rest (2026-12-12).
    # On heimdall ~/.bash_profile exists and sources only ~/.bashrc, which returns at once when not
    # interactive, so the block in ~/.profile was never read by a login shell that is not a prompt (a unit,
    # cron, an ssh command): the mise shim won, and `valknut-load --check` failed "pi first on PATH".
    *)   if [ -f "$HOME/.bash_profile" ]; then printf '%s\n' "$HOME/.bash_profile"
         elif [ -f "$HOME/.bash_login" ]; then printf '%s\n' "$HOME/.bash_login"
         else printf '%s\n' "$HOME/.profile"; fi
         printf '%s\n' "$HOME/.bashrc" ;;
  esac
}
pi_door_path_state() {  # written | stale (an older block) | absent
  local f st=written
  for f in $(pi_door_files); do
    [ -f "$f" ] && grep -qF "$PI_DOOR_MARK" "$f" 2>/dev/null || { printf 'absent'; return 0; }
    grep -qF "$PI_DOOR_VERSION" "$f" 2>/dev/null || st=stale
  done
  printf '%s' "$st"
}
pi_door_path_seat() {  # write the block where it lacks; replace an older one marker to marker; never touch a line of the operator's
  local f blk
  blk="$(pi_door_block)"
  for f in $(pi_door_files); do
    if grep -qF "$PI_DOOR_MARK" "$f" 2>/dev/null; then
      grep -qF "$PI_DOOR_VERSION" "$f" 2>/dev/null && continue
      [ -w "$f" ] || return 1
      cp -p "$f" "$f.bak-ymir-pi-door" 2>/dev/null || return 1
      PI_DOOR_BLK="$blk" python3 -c '
import os, sys
path, start, end = sys.argv[1:4]
lines = open(path, encoding="utf-8").read().split("\n")
out, skip = [], False
for ln in lines:
    if ln.strip() == start and not skip:
        out.extend(os.environ["PI_DOOR_BLK"].split("\n")); skip = True; continue
    if skip:
        if ln.strip() == end:
            skip = False
        continue
    out.append(ln)
open(path, "w", encoding="utf-8").write("\n".join(out))
' "$f" "$PI_DOOR_MARK" "$PI_DOOR_MARK_END" || return 1
      continue
    fi
    [ -w "$(dirname "$f")" ] || return 1
    { [ -s "$f" ] && printf '\n'; pi_door_block; } >>"$f" 2>/dev/null || return 1
  done
}

if command -v pi >/dev/null 2>&1 && want pi; then
  state="current"; detail=""
  if [ "$mode" = "check" ]; then
    if grep -qF "\"$ROOT/.pi/extensions\"" "$HOME/.pi/agent/settings.json" 2>/dev/null; then
      detail="settings extensions[] → $ROOT/.pi/extensions"
    else
      state="stale"; detail="settings extensions[] does not name the runtime's tree ($ROOT/.pi/extensions)"; stale=$((stale+1))
    fi
  else
    # PI_EXT_SRC is named, not left to the runtime's own valknut-load to resolve: a runtime deployed before
    # plan 248 P2 read runtime.env with sed and fell back to the working tree.
    if PI_EXT_SRC="$ROOT/.pi/extensions" bash "$ROOT/bin/seat/valknut-load.sh" --global >/dev/null 2>&1; then
      state="synced"; detail="settings extensions[] → $ROOT/.pi/extensions"
    else
      state="skip"; detail="valknut-load could not bind the seat"
    fi
  fi
  case "$(pi_door_state)" in
    current) detail="$detail · one-home door current" ;;
    stale)   if [ "$mode" = "check" ]; then
               detail="$detail · one-home door stale"; stale=$((stale+1)); [ "$state" = current ] && state="stale"
             elif pi_door_seat; then
               # A deploy is a COPY, and nothing re-ran it: measured 2026-11-13 on a second machine, the release
               # carried the fixed door while ~/.pi/agent/bin/pi still held the old rule that read a lone
               # `-e` as ownership — the seat there died of the very conflict this release fixed. Sync
               # re-seats a STALE door, not only an absent one.
               detail="$detail · one-home door re-seated (it was behind the tree)"
             else
               detail="$detail · one-home door STALE and not seatable ($PI_DOOR_DST)"
             fi ;;
    absent)  if [ "$mode" = "check" ]; then
               detail="$detail · one-home door ABSENT (a seat started in another checkout loads two homes)"
               stale=$((stale+1)); [ "$state" = current ] && state="stale"
             elif pi_door_seat; then
               detail="$detail · one-home door seated → $PI_DOOR_DST"
             else
               detail="$detail · one-home door NOT seated ($PI_DOOR_DST is not writable)"
             fi ;;
  esac
  if [ "${YMIR_PI_DOOR_PATH:-}" = print ]; then
    detail="$detail · PATH block (not written):"
    pi_door_block | sed 's/^/    # /'
  else
    case "$(pi_door_path_state)" in
      written) detail="$detail · door first on PATH (profile block written)" ;;
      stale|absent)  if [ "$mode" = "check" ]; then
                 detail="$detail · door NOT first on PATH (no current profile block — mise's prompt hook outruns an older one)"
                 stale=$((stale+1)); [ "$state" = current ] && state="stale"
               elif pi_door_path_seat; then
                 detail="$detail · door first on PATH (profile block written: $(pi_door_files | tr '\n' ' '))"
               else
                 detail="$detail · door PATH block NOT written (profile not writable)"
               fi ;;
    esac
  fi
  { [ "$state" = current ] && no_skill pi; } || say "  \"pi\",\"$state\",\"$detail\""
elif want pi; then
  say "  \"pi\",\"absent\",\"no pi on this host\""; absent=$((absent+1))
fi

# ── opencode: the plugin set (guards + the recovered ymir-tools) ──────────────
# ONE home. The source is .agents/harness/opencode/plugins; the deployed copy is
# ~/.config/opencode/plugins. OpenCode also auto-loads <project>/.opencode/plugins,
# so a symlink there registered every guard TWICE (6 plugins, 12 load failures,
# 2026-11-04). Never link the source into a project — deploy it here.
#
# V2 plugins import `@opencode/plugin` (and ymir-tools imports `effect`), so the
# deployed home must be able to resolve them. A missing node_modules is a plugin
# that cannot load at all; install it once, here, rather than failing per file.
if ! want opencode; then :
elif command -v opencode >/dev/null 2>&1; then
  if [ "$mode" = check ]; then no_skill opencode || say "  \"opencode\",\"current\",\"the ymir skill is seated\""; fi
  if [ -d "$ROOT/.agents/harness/opencode/plugins" ]; then
    copy_tree "$ROOT/.agents/harness/opencode/plugins" "$HOME/.config/opencode/plugins" "opencode" || true
    if [ "$mode" != "check" ] && command -v npm >/dev/null 2>&1; then
      if [ ! -d "$HOME/.config/opencode/node_modules/@opencode/plugin" ]; then
        ( cd "$HOME/.config/opencode" \
          && { [ -f package.json ] || printf '%s\n' '{"name":"ymir-opencode-plugins","private":true,"type":"module"}' >package.json; } \
          && npm install --no-audit --no-fund --silent @opencode/plugin effect >/dev/null 2>&1 ) \
          && say "  \"opencode-deps\",\"installed\",\"@opencode/plugin + effect in ~/.config/opencode\"" \
          || say "  \"opencode-deps\",\"absent\",\"npm could not install @opencode/plugin (plugins import it and will not load)\""
      fi
    fi
  else
    say "  \"opencode\",\"absent\",\"no .agents/harness/opencode/plugins in this tree\""
  fi
  [ "$mode" = "install" ] && say "  \"opencode\",\"note\",\"the twenty tools come from ymir-tools.ts; loaded by opencode's own config\"" || true
else
  say "  \"opencode\",\"absent\",\"no opencode on this host\""; absent=$((absent+1))
fi

# ── claude: the hook SCRIPTS; the JSON wiring is named, never merged blind ────
if command -v claude >/dev/null 2>&1; then
  no_skill claude || true
  copy_tree "$ROOT/.claude/hooks" "$HOME/.claude/hooks" "claude-hooks" || true
  # (plus the reply-back Stop hook, below: a turn's answer returns to its sender)
  # (and find-before-forge.sh, PreToolUse Write: a new script is shown the closest capability cards)
  # PreToolUse helm_guard.py (Bash|Write|Edit|MultiEdit) the helm takes the house's doors (plan 343),
  # run from the pin, no script copied. Then:
  # FIVE user-scope hooks, each wired as ONE NAMED entry in ~/.claude/settings.json, so they
  # serve EVERY project on the machine and never a single repo:
  #   SessionStart  saga-session.sh    Sága's ONE digest: it resolves the CURRENT home (project, then pin)
  #   SessionStart  load-agents-md.sh  Claude Code reads CLAUDE.md, never a project's AGENTS.md
  #   PreToolUse    eindri-only.sh      (Agent|Task) workers are Eindri, never Claude subagents
  #   PreToolUse    permissions-write.sh (Write|Edit|MultiEdit) an agent never writes the permissions file (plan 394)
  #   PreToolUse    nda-write.sh        (Write|Edit|MultiEdit) company/client names never enter the public tree (RULES/04)
  #   Stop          ymir-arm.sh         (asyncRewake) the Gná arm reaches a seat in ANY project — OPT-IN
  # The digest hook is ONE entry (plan 275 item 28): the user file once carried three, one per
  # home, each a hardcoded absolute path, so every compaction injected three full digests. The
  # installer now ALSO prunes any entry that still names saga-session-start.sh directly.
  # The global arm is OPT-IN (2026-11-12): it wakes every Claude session on the machine, in every
  # repository and with whatever permissions it holds, to act on the wake queue — and Gná writes lines
  # derived from inbound mail into that queue. Seated only when YMIR_CLAUDE_GLOBAL_ARM=1 or
  # $YMIR_HOME/config/claude-global-arm reads `on`; inside the house the project hook arms it anyway.
  # An entry whose hook command names the script is current; none is added on install (one
  # backup kept per run) and reported stale on --check. Nothing else in the file moves.
  if [ -f "$ROOT/.claude/hooks/load-agents-md.sh" ]; then
    _arm_opt="off"
    _home=""; command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root _home 2>/dev/null || _home="${YMIR_HOME:-}"
    if [ "${YMIR_CLAUDE_GLOBAL_ARM:-}" = 1 ]; then _arm_opt="on"
    elif [ -r "$_home/config/claude-global-arm" ] && [ "$(tr -d '[:space:]' < "$_home/config/claude-global-arm" 2>/dev/null)" = on ]; then _arm_opt="on"; fi
    _wired="$(python3 - "$HOME/.claude/settings.json" "$mode" "$_arm_opt" <<'PY' 2>/dev/null
import json, os, shutil, sys, datetime
dst, mode, arm_opt = sys.argv[1], sys.argv[2], sys.argv[3]

# The helm guard (plan 343) runs straight from the pin; a machine without it is not stopped.
HELM_GUARD_CMD = 'g="${YMIR_RUNTIME:-$HOME/ymir-runtime}/bin/gates/checks/helm_guard.py"; [ -f "$g" ] || exit 0; exec python3 "$g" --claude'

# (name, event, fragment, entry) — entry is the exact object to append when absent.
desired = [
    ("claude-helm-guard", "PreToolUse", "helm_guard.py", {
        "matcher": "Bash|Write|Edit|MultiEdit",
        "hooks": [{"type": "command", "command": HELM_GUARD_CMD, "timeout": 30}]}),
    # Sága's ONE digest (plan 275 item 28). It RESOLVES the current home at run time
    # (the project, then the pin), so one entry serves every checkout on the machine —
    # the three hardcoded per-home entries it replaces are pruned below.
    ("claude-saga-session", "SessionStart", "saga-session.sh", {
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/saga-session.sh"', "timeout": 120}]}),
    ("claude-agents-md", "SessionStart", "load-agents-md.sh", {
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/load-agents-md.sh"', "timeout": 5}]}),
    ("claude-eindri-only", "PreToolUse", "eindri-only.sh", {
        "matcher": "Agent|Task",
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/eindri-only.sh"', "timeout": 10}]}),
    ("claude-nda-write", "PreToolUse", "nda-write.sh", {
        "matcher": "Write|Edit|MultiEdit",
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/nda-write.sh"', "timeout": 10}]}),
    ("claude-permissions-write", "PreToolUse", "permissions-write.sh", {
        "matcher": "Write|Edit|MultiEdit",
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/permissions-write.sh"', "timeout": 10}]}),
    ("claude-find-before-forge", "PreToolUse", "find-before-forge.sh", {
        "matcher": "Write",
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/find-before-forge.sh"', "timeout": 10}]}),
    ("claude-errand-stop", "Stop", "errand-stop.sh", {
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/errand-stop.sh"', "timeout": 30}]}),
    ("claude-reply-back", "Stop", "reply-back.sh", {
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/reply-back.sh"', "timeout": 150}]}),
    ("claude-ymir-arm", "Stop", "ymir-arm.sh", {
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/ymir-arm.sh"',
                   "asyncRewake": True, "timeout": 28800}]}),
    ("claude-session-secret", "SessionEnd", "session-end-secret.sh", {
        "hooks": [{"type": "command",
                   "command": 'bash "$HOME/.claude/hooks/session-end-secret.sh"', "timeout": 60}]}),
]

try:
    doc = json.load(open(dst)) if os.path.exists(dst) else {}
    if not isinstance(doc, dict):
        raise ValueError
except Exception:
    for name, _e, _f, _x in desired:
        print(f"{name}|skip|~/.claude/settings.json does not parse — left untouched")
    raise SystemExit

changed = False
for name, event, frag, entry in desired:
    hooks = doc.get("hooks") if isinstance(doc.get("hooks"), dict) else {}
    entries = hooks.get(event) or []
    if any(frag in (h.get("command") or "") for e in entries for h in (e.get("hooks") or [])):
        print(f"{name}|current|{event} already names {frag}")
        continue
    if name == "claude-ymir-arm" and arm_opt != "on":
        # opt-in: never added unasked, never reported stale; an operator's existing entry is left alone
        print(f"{name}|opt-in|not seated — YMIR_CLAUDE_GLOBAL_ARM=1 or config/claude-global-arm=on seats it")
        continue
    if mode == "check":
        print(f"{name}|stale|no {event} entry names {frag}")
        continue
    doc.setdefault("hooks", {}).setdefault(event, []).append(entry)
    changed = True
    print(f"{name}|wired|one {event} entry added for {frag} (backup kept)")

if changed and mode != "check":
    try:
        if os.path.exists(dst):
            shutil.copy2(dst, dst + ".bak-" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S"))
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        json.dump(doc, open(dst, "w"), indent=2)
        open(dst, "a").write("\n")
    except Exception as exc:
        print(f"claude-hooks|fail|could not write {dst}: {exc}")

# THE PER-HOME DIGESTS GO (plan 275 item 28, measured 2026-11-14). The user file carried
# one SessionStart entry per home — the checkout, a worktree, the pin — each a hardcoded
# absolute path, so every start and every compaction injected three ~56 KB digests. One
# hook (claude-saga-session) resolves the current home instead; any entry still naming
# saga-session-start.sh directly is the duplicate and is pruned, whatever its path.
def _prune_saga(doc):
    hooks = doc.get("hooks") if isinstance(doc.get("hooks"), dict) else {}
    entries = hooks.get("SessionStart") or []
    kept, gone = [], 0
    for e in entries:
        hs = e.get("hooks") or []
        keep = [h for h in hs if "saga-session-start.sh" not in (h.get("command") or "")]
        gone += len(hs) - len(keep)
        if keep:
            e = dict(e); e["hooks"] = keep; kept.append(e)
        elif not hs:
            kept.append(e)
    return kept, gone

if not changed or mode == "check":
    try:
        doc = json.load(open(dst)) if os.path.exists(dst) else {}
        if not isinstance(doc, dict):
            raise ValueError
    except Exception:
        doc = None
if isinstance(doc, dict):
    _kept, _gone = _prune_saga(doc)
    if _gone:
        if mode == "check":
            print(f"claude-saga-prune|stale|{_gone} hardcoded saga-session-start.sh SessionStart hook(s) still seated in {dst}")
        else:
            doc.setdefault("hooks", {})["SessionStart"] = _kept
            try:
                if os.path.exists(dst):
                    shutil.copy2(dst, dst + ".bak-" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S"))
                json.dump(doc, open(dst, "w"), indent=2)
                open(dst, "a").write("\n")
                print(f"claude-saga-prune|wired|{_gone} hardcoded digest hook(s) removed — one hook now resolves the current home")
            except Exception as exc:
                print(f"claude-saga-prune|fail|could not write {dst}: {exc}")
    else:
        print("claude-saga-prune|current|no hardcoded digest hook is seated (one hook, one home)")
PY
)"
    while IFS='|' read -r _hn _hs _hd; do
      [ -n "$_hn" ] || continue
      case "$_hs" in
        wired)   say "  \"$_hn\",\"synced\",\"$_hd\""; changed=$((changed+1)) ;;
        stale)   say "  \"$_hn\",\"stale\",\"$_hd\""; stale=$((stale+1)) ;;
        current) say "  \"$_hn\",\"current\",\"$_hd\"" ;;
        *)       say "  \"$_hn\",\"$_hs\",\"$_hd\"" ;;
      esac
    done <<< "$_wired"
    unset _wired
  fi
  # ONE CORE IN EVERY DIRECTORY (plan 369 item 7). ~/.claude/CLAUDE.md (the seat render) imports the PINNED
  # core. Inside a Ymir tree, that tree's own CLAUDE.md (`@AGENTS.md`) would load a second copy, so this user's
  # settings exclude the Ymir trees' CLAUDE.md files (claudeMdExcludes, matched on absolute paths). Only Ymir's
  # trees are named: the working clone and its worktrees, the releases and the shared clone's worktrees.
  # An operator's other patterns are kept; a pattern is added when absent and never removed.
  _ex_tree="$(cd "$TREE_ROOT" 2>/dev/null && git rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##')"
  _ex="$(python3 - "$HOME/.claude/settings.json" "$mode" "$HOME" "${_ex_tree:-$TREE_ROOT}" <<'PY' 2>/dev/null
import json, os, shutil, sys, datetime
dst, mode, home, tree = sys.argv[1:5]
want = [
    os.path.join(home, ".local/share/ymir/**/CLAUDE.md"),
    os.path.join(home, "ymir-runtime/CLAUDE.md"),
]
if tree and not tree.startswith(os.path.join(home, ".local/share/ymir")):
    want += [os.path.join(tree, "CLAUDE.md"), os.path.join(tree, ".yggdrasil/*/CLAUDE.md")]
try:
    doc = json.load(open(dst)) if os.path.exists(dst) else {}
    if not isinstance(doc, dict):
        raise ValueError
except Exception:
    print("claude-md-excludes|skip|~/.claude/settings.json does not parse — left untouched"); raise SystemExit
have = doc.get("claudeMdExcludes") if isinstance(doc.get("claudeMdExcludes"), list) else []
missing = [w for w in want if w not in have]
if not missing:
    print("claude-md-excludes|current|a Ymir tree's own CLAUDE.md is excluded, so the core loads once")
elif mode == "check":
    print("claude-md-excludes|stale|%d Ymir tree pattern(s) missing from claudeMdExcludes" % len(missing))
else:
    doc["claudeMdExcludes"] = have + missing
    try:
        if os.path.exists(dst):
            shutil.copy2(dst, dst + ".bak-" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S"))
        json.dump(doc, open(dst, "w"), indent=2); open(dst, "a").write("\n")
        print("claude-md-excludes|wired|%d pattern(s) added: a Ymir tree's CLAUDE.md no longer loads a second core" % len(missing))
    except Exception as exc:
        print("claude-md-excludes|fail|could not write %s: %s" % (dst, exc))
PY
)"
  IFS='|' read -r _hn _hs _hd <<< "$_ex"
  case "$_hs" in
    wired) say "  \"$_hn\",\"synced\",\"$_hd\""; changed=$((changed+1)) ;;
    stale) say "  \"$_hn\",\"stale\",\"$_hd\""; stale=$((stale+1)) ;;
    "")    : ;;
    *)     say "  \"$_hn\",\"$_hs\",\"$_hd\"" ;;
  esac
  unset _ex _ex_tree
  # RULES/53 (plan 441, P-0181): every Claude seat on this machine says no AI attribution trailer or footer,
  # in every repository it works in, from the seat render rather than the brief's word alone.
  _attr="$(python3 - "$HOME/.claude/settings.json" "$mode" <<'PY' 2>/dev/null
import json, os, shutil, sys, datetime
dst, mode = sys.argv[1:3]
try:
    doc = json.load(open(dst)) if os.path.exists(dst) else {}
    if not isinstance(doc, dict):
        raise ValueError
except Exception:
    print("claude-attribution|skip|~/.claude/settings.json does not parse — left untouched"); raise SystemExit
attr = doc.get("attribution") if isinstance(doc.get("attribution"), dict) else {}
ok = doc.get("includeCoAuthoredBy") is False and attr.get("commit") == "" and attr.get("pr") == ""
if ok:
    print("claude-attribution|current|includeCoAuthoredBy is false and attribution is off")
elif mode == "check":
    print("claude-attribution|stale|the Claude seat settings would allow an AI attribution trailer or PR footer")
else:
    doc["includeCoAuthoredBy"] = False
    doc["attribution"] = {"commit": "", "pr": ""}
    try:
        if os.path.exists(dst):
            shutil.copy2(dst, dst + ".bak-" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S"))
        json.dump(doc, open(dst, "w"), indent=2); open(dst, "a").write("\n")
        print("claude-attribution|wired|includeCoAuthoredBy is false and attribution is off")
    except Exception as exc:
        print("claude-attribution|fail|could not write %s: %s" % (dst, exc))
PY
)"
  IFS='|' read -r _hn _hs _hd <<< "$_attr"
  case "$_hs" in
    wired) say "  \"$_hn\",\"synced\",\"$_hd\""; changed=$((changed+1)) ;;
    stale) say "  \"$_hn\",\"stale\",\"$_hd\""; stale=$((stale+1)) ;;
    "")    : ;;
    *)     say "  \"$_hn\",\"$_hs\",\"$_hd\"" ;;
  esac
  unset _attr _hn _hs _hd
  if [ -f "$ROOT/.claude/settings.json" ]; then
    # The house's own hooks live in the PROJECT-scope file, which Claude auto-loads inside this
    # repo; they are deliberately not mirrored into the user file (they name $CLAUDE_PROJECT_DIR).
    # So the honest check is that the file parses — the three user-scope hooks are checked above.
    if [ "$(command -v python3)" ] && python3 - "$ROOT/.claude/settings.json" <<'PY'
import json, sys
json.load(open(sys.argv[1]))
PY
    then
      say "  \"claude-house\",\"current\",\"the house's project-scope hooks parse (auto-loaded in this repo)\""
    else
      say "  \"claude-house\",\"stale\",\"the house's .claude/settings.json does not parse\""
      [ "$mode" = "check" ] && stale=$((stale+1))
    fi
  fi
  # The doors (plan 239 P1): the same MCP set Pi carries, seated through `claude mcp add`.
  if [ -x "$ROOT/bin/bridge/mcp-config.sh" ]; then
    if [ "$mode" = "check" ]; then
      if bash "$ROOT/bin/bridge/mcp-config.sh" claude --check >/dev/null 2>&1; then
        say "  \"claude-mcp\",\"current\",\"the well-door set is seated (no engram)\""
      else
        say "  \"claude-mcp\",\"stale\",\"a Ymir door is missing — bin/bridge/mcp-config.sh claude\""; stale=$((stale+1))
      fi
    elif bash "$ROOT/bin/bridge/mcp-config.sh" claude >/dev/null 2>&1; then
      say "  \"claude-mcp\",\"current\",\"the well-door set is seated (user scope, no engram)\""
    else
      say "  \"claude-mcp\",\"stale\",\"mcp-config.sh claude could not seat every door\""
    fi
  fi
else
  say "  \"claude\",\"absent\",\"no claude on this host\""; absent=$((absent+1))
fi

# ── hermes: the seat — doors by the pin, the skills shelf, the worker script (plan 317 slice 5) ──
# The descriptor `.agents/harnesses/hermes.yaml` names the seat door; install and Gróa's update run it,
# `--check` compares VALUES through it. The seat's own last line is the row's detail, and a failure is
# printed in the seat's own words — never "not installed" for a seat that broke.
if ! want hermes; then :
elif command -v hermes >/dev/null 2>&1; then
  _hs_door="$ROOT/bin/seat/hermes-seat.sh"
  if [ ! -x "$_hs_door" ]; then
    say "  \"hermes\",\"stale\",\"no seat door at $_hs_door\""; stale=$((stale+1))
  else
    if [ "$mode" = "check" ]; then _hs_out="$(bash "$_hs_door" --check 2>&1)"; _hs_rc=$?
    else _hs_out="$(bash "$_hs_door" 2>&1)"; _hs_rc=$?; fi
    _hs_last="$(printf '%s\n' "$_hs_out" | grep -v '^  "' | tail -1 | tr '"' "'")"
    if [ "$_hs_rc" -eq 0 ] && no_skill hermes; then
      :
    elif [ "$_hs_rc" -ne 0 ]; then
      say "  \"hermes\",\"stale\",\"$_hs_last\""; stale=$((stale+1))
      printf '%s\n' "$_hs_out" | grep -E '^  "|^error:|^help:' | sed 's/^/    /'
    elif [ "$mode" != "check" ] && ! printf '%s' "$_hs_out" | grep -q 'nothing to change'; then
      say "  \"hermes\",\"synced\",\"$_hs_last\""; changed=$((changed+1))
    else
      say "  \"hermes\",\"current\",\"$_hs_last\""
    fi
  fi
  unset _hs_door _hs_out _hs_rc _hs_last
else
  say "  \"hermes\",\"absent\",\"no hermes on this host\""; absent=$((absent+1))
fi

# ── codex: hooks.json and the skills links ───────────────────────────────────
if ! want codex; then :
elif command -v codex >/dev/null 2>&1; then
  if { [ ! -f "$ROOT/.codex/hooks.json" ] || cmp -s "$ROOT/.codex/hooks.json" "$HOME/.codex/hooks.json" 2>/dev/null; } && no_skill codex; then
    :
  elif [ -f "$ROOT/.codex/hooks.json" ]; then
    if cmp -s "$ROOT/.codex/hooks.json" "$HOME/.codex/hooks.json" 2>/dev/null; then
      say "  \"codex\",\"current\",\"hooks.json matches the tree\""
    elif [ "$mode" = "check" ]; then
      say "  \"codex\",\"stale\",\"hooks.json differs\""; stale=$((stale+1))
    else
      mkdir -p "$HOME/.codex"
      [ -f "$HOME/.codex/hooks.json" ] && cp -p "$HOME/.codex/hooks.json" "$HOME/.codex/hooks.json.bak-$(date -u +%Y%m%d-%H%M%S)"
      cp -p "$ROOT/.codex/hooks.json" "$HOME/.codex/hooks.json" && say "  \"codex\",\"synced\",\"hooks.json\""
    fi
  else
    say "  \"codex\",\"current\",\"no hooks.json in the tree for codex\""
  fi
else
  say "  \"codex\",\"absent\",\"no codex on this host\""; absent=$((absent+1))
fi

# ── zed: skills natively, AGENTS.md natively, context servers by a NAMED merge ─
if ! want zed; then :
elif command -v zed >/dev/null 2>&1 || [ -d "$HOME/.config/zed" ]; then
  # .agents/skills is Zed's own shelf too, so nothing is copied for skills — it reads the same tree.
  if [ -d "$ROOT/.agents/skills" ]; then
    say "  \"zed\",\"current\",\".agents/skills is Zed's native shelf — nothing to copy\""
  fi
  if [ -f "$HOME/.config/zed/settings.json" ] && python3 - "$HOME/.config/zed/settings.json" <<'PY2' >/dev/null 2>&1
import json, sys
d = json.load(open(sys.argv[1]))
sys.exit(0 if isinstance(d.get("context_servers"), dict) and d["context_servers"] else 3)
PY2
  then
    say "  \"zed\",\"current\",\"context_servers wired in ~/.config/zed/settings.json\""
  else
    say "  \"zed\",\"note\",\"context_servers is empty or absent — a NAMED merge, never blind: the key is context_servers, not mcpServers\""
  fi
else
  say "  \"zed\",\"absent\",\"no zed on this host\""; absent=$((absent+1))
fi

# ── cursor: the rules ────────────────────────────────────────────────────────
if ! want cursor; then :
elif command -v cursor-agent >/dev/null 2>&1 || command -v cursor >/dev/null 2>&1; then
  copy_tree "$ROOT/.cursor/rules" "$HOME/.cursor/rules" "cursor-rules" || true
else
  say "  \"cursor\",\"absent\",\"no cursor on this host\""; absent=$((absent+1))
fi

# ── every root: the ONE Ymir skill and its unscanned store (plan 248 P3b) ────
# ~/.agents/skills/ymir is read natively by pi, OpenCode and Codex; Claude gets
# ~/.claude/skills/ymir as a link. Its SKILL.md is the generated index of every
# skill on every shelf, by path into ~/.local/share/ymir/skills — a store no harness
# scans, so the per-turn cost is one description, not two hundred (RULES/51).
SKIDX="$ROOT/bin/agents/skill-index.sh"
if ! want ymir-skill; then :
elif [ -f "$SKIDX" ] && grep -q -- '--root-check' "$SKIDX" 2>/dev/null; then
  if [ "$mode" = "check" ]; then
    if _ro="$(bash "$SKIDX" --root-check 2>&1)"; then
      say "  \"ymir-skill\",\"current\",\"$(printf '%s' "$_ro" | tail -1 | tr '"' "'")\""
    else
      say "  \"ymir-skill\",\"stale\",\"$(printf '%s' "$_ro" | head -1 | tr '"' "'") — bin/agents/skill-index.sh --root\""
      stale=$((stale+1))
    fi
  elif _ro="$(bash "$SKIDX" --root 2>&1)"; then
    say "  \"ymir-skill\",\"synced\",\"$(printf '%s' "$_ro" | tail -1 | tr '"' "'")\""
  else
    say "  \"ymir-skill\",\"stale\",\"$(printf '%s' "$_ro" | head -1 | tr '"' "'")\""
  fi
  unset _ro
else
  say "  \"ymir-skill\",\"skip\",\"$ROOT predates the one Ymir skill (plan 248 P3b) — the next update seats it\""
fi

if [ "$mode" = "check" ] && [ "$stale" -gt 0 ]; then
  say "help: bin/seat/harness-extensions-install.sh (syncs every harness present; never merges a JSON you own)"
  exit 1
fi
if [ "$mode" = "check" ]; then
  printf 'harness_extensions[1]{state}:\n  "current","every harness present on this host carries the tree'"'"'s set"\n'
fi
exit 0
