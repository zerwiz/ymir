#!/usr/bin/env bash
# generated-guard.sh — generated registers are built, never committed by a PR (plan 443).
#
#   generated-guard.sh --staged             unstage any added/modified generated file (the pre-commit hook)
#   generated-guard.sh --check [--base REF] refuse when a generated file is tracked or this branch adds one
#   generated-guard.sh --help
#
# The one set (plan 443): FEATURES.md, the bin/ inventory tree, the backend README, the capability
# register and its fragments — plus the obsolete bin/.agents copy. They are built at release
# (bin/engine/release.sh build), ignored by git, and never enter a PR diff, so two branches cannot
# collide on them. A one-time removal from tracking (status D) is allowed: that is the untracking
# itself, not a new generated change.
set -u

is_generated() {
  # ERE, not a shell case: `*` in a case pattern also matches `/`, which would catch the hand-written
  # template bin/collab/kit/docs/templates/INDEX.md. Only a one-folder bin/<folder>/INDEX.md is generated.
  [[ "$1" =~ ^(FEATURES\.md|bin/README\.md|bin/INDEX\.md|bin/[^/]+/INDEX\.md|bin/\.agents/assets/agents/capabilities\.md|\.agents/backend/README\.md|\.agents/assets/agents/capabilities\.md|\.agents/assets/agents/capabilities/[^/]+\.md)$ ]]
}

MODE="${1:---check}"
shift 2>/dev/null || true
BASE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="${2-}"; shift 2 ;;
    --base=*) BASE="${1#--base=}"; shift ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'error: unknown argument %s\nhelp: .githooks/generated-guard.sh [--staged|--check [--base REF]]\n' "$1" >&2; exit 2 ;;
  esac
done

cd "$(git rev-parse --show-toplevel 2>/dev/null)" || { printf 'generated-guard: not inside a git working tree\n' >&2; exit 2; }

case "$MODE" in
  --staged)
    unstaged=0
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      is_generated "$p" || continue
      git reset -q HEAD -- "$p" 2>/dev/null || git rm -q --cached -- "$p" 2>/dev/null || true
      printf 'generated-guard: not staging %s — a generated register is built at release, never committed by a PR\n' "$p" >&2
      unstaged=1
    done < <(git diff --cached --name-only --diff-filter=AMRC 2>/dev/null)
    [ "$unstaged" = 0 ] && printf 'generated_guard[1]{staged,verdict}:\n  "0","clear"\n'
    exit 0 ;;
  --check|check)
    fail=0
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      if is_generated "$p"; then
        printf '  "tracked generated file","%s","built at release, not versioned (plan 443)"\n' "$p"
        fail=1
      fi
    done < <(git ls-files 2>/dev/null)
    if [ -n "$BASE" ] && git rev-parse -q --verify "$BASE^{commit}" >/dev/null 2>&1; then
      while IFS=$'\t' read -r st p rest; do
        [ -n "${p:-}" ] || continue
        [ "$st" = "D" ] && continue
        for f in "$p" ${rest:-}; do
          is_generated "$f" || continue
          printf '  "this branch changes a generated file","%s","status %s — a generated register is built at release, never committed by a PR"\n' "$f" "$st"
          fail=1
        done
      done < <(git diff --name-status "$BASE...HEAD" 2>/dev/null || git diff --name-status "$BASE" HEAD 2>/dev/null)
    fi
    if [ "$fail" = 0 ]; then
      printf 'generated_guard[1]{finding,verdict}:\n  "none","clear — no generated register is tracked or added by this branch"\n'
      exit 0
    fi
    printf 'generated-guard: a generated register is tracked or added by this branch — it is built at release, never committed by a PR\n' >&2
    printf 'help: untrack it (git rm --cached <file>) and run bin/gates/registers.sh generate locally; release builds it\n' >&2
    exit 1 ;;
  *) printf 'error: unknown mode %s\nhelp: .githooks/generated-guard.sh [--staged|--check [--base REF]]\n' "$MODE" >&2; exit 2 ;;
esac
