#!/usr/bin/env bash
# find-before-forge.sh — Claude Code PreToolUse (Write): before a NEW script lands under bin/, tools/ or
# scripts/, show the closest capability cards (plan 385). It only adds context: it never blocks a write,
# and a project with no card door is left alone.
set -u
call="$(cat)"
case "$call" in *'"file_path"'*) ;; *) exit 0 ;; esac
for root in "${CLAUDE_PROJECT_DIR:-}" "${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"; do
  [ -n "$root" ] && [ -r "$root/bin/gates/capability_cards.py" ] || continue
  printf '%s' "$call" | timeout 8 python3 "$root/bin/gates/capability_cards.py" before-write --claude-hook
  break
done
exit 0
