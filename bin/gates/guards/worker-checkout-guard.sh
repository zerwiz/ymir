#!/usr/bin/env bash
# worker-checkout-guard.sh — a worker commits in its own worktree, never in the main checkout (P-0037).
#
# A worker is a seat with its own machine state (…/ymir/seats/<name>, set by the seating door). The main checkout is
# the one whose git dir is the common git dir. Exit: 0 go on · 1 refused.
case "${1-}" in -h|--help) sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
case "${BROKK_STATE_OVERRIDE:-}" in */ymir/seats/*) ;; *) exit 0 ;; esac
dirs="$(git rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null)" || exit 0
[ "$(printf '%s\n' "$dirs" | sed -n 1p)" = "$(printf '%s\n' "$dirs" | sed -n 2p)" ] || exit 0
printf 'refused: a worker does not commit in the main checkout (%s)\n' "$(git rev-parse --show-toplevel)" >&2
printf 'help: work in the errand worktree — cd .yggdrasil/<errand> (git worktree list)\n' >&2
exit 1
