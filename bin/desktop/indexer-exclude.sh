#!/usr/bin/env bash
# indexer-exclude.sh — keep the desktop's file indexer (GNOME LocalSearch / Tracker 3) out of build output and
# worktrees, once, by the operator's hand (2026-12-03).
#
# Measured on a dev box: localsearch-3 at about 90% of a core for 8 days, re-reading build trees as every build
# rewrote them. A folder holding `.git` is already skipped by the indexer's own default; what it still walked
# was everything else a build or a tool leaves: cargo `target/`, `node_modules/`, Python venvs, caches, and the
# worktree parents. This ADDS to the indexer's ignore lists and never removes an entry:
#
#   ignored-directories-with-content  + CACHEDIR.TAG   (cargo target dirs, venvs and pytest caches write it)
#   ignored-directories               + target node_modules .venv .yggdrasil *-wt
#
#   indexer-exclude.sh                    show what would change (the default; nothing is written)
#   indexer-exclude.sh --apply [--changelog <file>]
#                                         write the settings; with --changelog, append a dated line to that
#                                         machine changelog (the path is the operator's, never guessed)
#   indexer-exclude.sh --check            exit 1 when an entry is missing
#
# Without the indexer's schema (another desktop, macOS, no GNOME) it says SKIP and exits 0.
# Test seam: GSETTINGS (the gsettings binary). Exit: 0 done or nothing to do · 1 --check found a gap · 2 usage.
# card:
#   id: indexer-exclude
#   does: add build, cache and worktree folders to the desktop indexer's ignore lists, once, by the operator's hand
#   when: the desktop indexer burns CPU on build trees; keep it out of target, node_modules and worktrees
#   run: bin/desktop/indexer-exclude.sh [--apply]
#   effect: read, write, operator
#   test: bin/desktop/tests/test_indexer_exclude.sh
#   reason: no Ymir door touched the desktop indexer; Omarchy's skill edits ~/.config, not GNOME's settings
# end card
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'indexer-exclude.sh — keep the desktop file indexer out of build output and worktrees (adds, never removes).'; exit 0 ;; esac; fi
set -u
GS="${GSETTINGS:-gsettings}"
SCHEMA=org.freedesktop.Tracker3.Miner.Files
WITH_CONTENT=(CACHEDIR.TAG)
DIRS=(target node_modules .venv .yggdrasil '*-wt')

mode=show changelog=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) mode=apply ;;
    --check) mode=check ;;
    --changelog) changelog="${2:-}"; shift ;;
    *) printf 'indexer-exclude: unknown argument %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

if ! command -v "$GS" >/dev/null 2>&1 || ! "$GS" list-keys "$SCHEMA" >/dev/null 2>&1; then
  printf 'SKIP  no desktop indexer schema (%s) here — nothing to do\n' "$SCHEMA"; exit 0
fi

# merged <key> <entry…> — prints the new GVariant list when an entry is missing, nothing when all are there
merged() {
  local key=$1; shift
  "$GS" get "$SCHEMA" "$key" | python3 -c '
import ast, sys
raw = sys.stdin.read().strip()
if raw.startswith("@as "): raw = raw[4:]
have = list(ast.literal_eval(raw)) if raw else []
add = [a for a in sys.argv[1:] if a not in have]
if add: print(repr(have + add)); print("+ " + " ".join(add), file=sys.stderr)
' "$@"
}

changed=0 gaps=0
for spec in "ignored-directories-with-content:${WITH_CONTENT[*]}" "ignored-directories:${DIRS[*]}"; do
  key="${spec%%:*}"; read -r -a want <<<"${spec#*:}"
  new="$(merged "$key" "${want[@]}" 2>"${TMPDIR:-/tmp}/indexer-exclude.$$")"; added="$(cat "${TMPDIR:-/tmp}/indexer-exclude.$$")"
  rm -f "${TMPDIR:-/tmp}/indexer-exclude.$$"
  if [ -z "$new" ]; then printf 'ok    %s holds every entry\n' "$key"; continue; fi
  gaps=1
  case "$mode" in
    apply) "$GS" set "$SCHEMA" "$key" "$new" && { printf 'set   %s %s\n' "$key" "$added"; changed=1; } ;;
    *)     printf 'would %s %s\n' "$key" "$added" ;;
  esac
done

if [ "$mode" = apply ] && [ "$changed" = 1 ] && [ -n "$changelog" ]; then
  printf '\n## %s — desktop indexer kept out of build output (Ymir bin/desktop/indexer-exclude.sh)\n\n- what: LocalSearch ignored-directories-with-content += %s; ignored-directories += %s (added, nothing removed)\n- why: localsearch-3 spent days re-reading cargo target dirs, node_modules, venvs and worktrees\n- undo: gsettings reset %s ignored-directories; gsettings reset %s ignored-directories-with-content\n' \
    "$(date +%Y-%m-%d)" "${WITH_CONTENT[*]}" "${DIRS[*]}" "$SCHEMA" "$SCHEMA" >>"$changelog" \
    && printf 'noted in %s\n' "$changelog"
fi
[ "$mode" = check ] && [ "$gaps" = 1 ] && exit 1
[ "$mode" = show ] && [ "$gaps" = 1 ] && printf 'run with --apply to write these (and --changelog <file> to record it)\n'
exit 0
