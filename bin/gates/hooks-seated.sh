#!/usr/bin/env bash
# card:
#   id: hooks-seated
#   does: check a checkout's git hooks are seated, or seat its .githooks / Ymir's worker hooks
#   when: seat a worker; hooks check; source hooks; worker hooks
#   run: bin/gates/hooks-seated.sh --check <path>
#   effect: read, write
#   test: bin/gates/tests/test_hooks_seated.sh
#   reason: a source clone and plain project checkout met no gate, so no commit or push there was checked
# end card
# hooks-seated.sh — are this checkout's git hooks actually seated, and seat the worker hooks where needed (plan 441).
#
#   hooks-seated.sh --check [<path>]                 exit 0 only when pre-commit, commit-msg and pre-push are
#                                                    executable at the hooks path git actually consults
#   hooks-seated.sh --seat [<path>] [--ymir <root>]  seat this repository's .githooks, or Ymir's worker-hooks
#                                                    (per-worktree) for a repository that ships no gates of its own
#
# A checkout that ships `.githooks/` (Ymir and every gate-pack repository) must have core.hooksPath pointed at
# it (or identical installed copies); a plain project repository gets Ymir's worker hooks (attribution strip,
# delivery guard, worker-checkout guard) in its worktree config, chained to its own hooks.
set -u
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YMIR_ROOT="$(cd "$SELF_DIR/../.." && pwd)"
ACTION=""; TARGET=""
while [ $# -gt 0 ]; do
  case "$1" in
    --check|--seat) ACTION="${1#--}"; shift ;;
    --ymir) YMIR_ROOT="${2:-$YMIR_ROOT}"; shift 2 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) TARGET="$1"; shift ;;
  esac
done
[ -n "$ACTION" ] || { echo "usage: hooks-seated.sh --check|--seat [<path>]" >&2; exit 2; }
TARGET="${TARGET:-$PWD}"
REPO="$(git -C "$TARGET" rev-parse --show-toplevel 2>/dev/null || true)"
[ -n "$REPO" ] || { echo "hooks-seated: $TARGET is not a git checkout" >&2; exit 1; }
COMMON="$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
ships_gates=0
if [ -x "$REPO/.githooks/pre-push" ] && [ -x "$REPO/.githooks/pre-commit" ] && [ -x "$REPO/.githooks/commit-msg" ]; then
  ships_gates=1
fi

seat() {
  if [ "$ships_gates" = 1 ]; then
    local hp; hp="$(git -C "$REPO" config --get core.hooksPath 2>/dev/null || true)"
    if [ -z "$hp" ]; then
      git -C "$REPO" config core.hooksPath .githooks || return 1
      echo "hooks-seated: seated core.hooksPath=.githooks in $REPO"
    fi
    return 0
  fi
  local wh="$YMIR_ROOT/bin/gates/worker-hooks"
  [ -x "$wh/pre-push" ] && [ -x "$wh/pre-commit" ] && [ -x "$wh/commit-msg" ] || {
    echo "hooks-seated: worker hooks are missing at $wh" >&2; return 1; }
  # per-worktree config: a client repository's main checkout keeps its own settings
  git -C "$REPO" config extensions.worktreeConfig true 2>/dev/null || true
  if git -C "$REPO" config --worktree core.hooksPath "$wh" 2>/dev/null; then
    echo "hooks-seated: seated worker hooks ($wh) for $REPO"
  else
    git -C "$REPO" config core.hooksPath "$wh" || return 1
    echo "hooks-seated: seated worker hooks ($wh) in $REPO"
  fi
}

check() {
  local hooks hp miss="" h
  hooks="$(git -C "$REPO" rev-parse --git-path hooks 2>/dev/null || true)"
  [ -n "$hooks" ] || { echo "hooks-seated: git cannot name the hooks path for $REPO" >&2; return 1; }
  case "$hooks" in /*) ;; *) hooks="$REPO/$hooks" ;; esac
  for h in pre-commit commit-msg pre-push; do
    if [ ! -x "$hooks/$h" ]; then miss="$miss $h"; fi
  done
  if [ -n "$miss" ]; then
    printf 'hooks-seated: NOT seated in %s — missing at %s:%s\n' "$REPO" "$hooks" "$miss" >&2
    printf 'help: run bin/gates/hooks-seated.sh --seat %s (or bin/gates/guards/fixes-guard.sh --install in a Ymir tree)\n' "$REPO" >&2
    return 1
  fi
  if [ "$ships_gates" = 1 ]; then
    hp="$(git -C "$REPO" config --get core.hooksPath 2>/dev/null || true)"
    if [ "$hp" != ".githooks" ]; then
      for h in pre-commit commit-msg pre-push; do
        cmp -s "$hooks/$h" "$REPO/.githooks/$h" || {
          printf 'hooks-seated: the installed %s in %s drifted from .githooks/%s\n' "$h" "$REPO" "$h" >&2
          printf 'help: run bin/gates/guards/fixes-guard.sh --install\n' >&2
          return 1; }
      done
    fi
  fi
  printf 'hooks-seated[1]{repo,hooks,state}:\n  "%s","%s","seated"\n' "$REPO" "$hooks"
  return 0
}

case "$ACTION" in
  seat) seat; rc=$? ;;
  check) check; rc=$? ;;
esac
exit "${rc:-1}"
