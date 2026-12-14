#!/usr/bin/env bash
# problem.sh — the one door that files a fault in a project's problem register (plan 424).
# card:
#   id: problem-register
#   does: file a fault (a row with evidence and an owner) in the home's problem register, or move its state
#   when: found a fault; report a problem; file a bug in the register; problem register; guard a fault
#   run: bin/records/problem.sh add <project> --what "<fault>" --evidence "<command>" --owner <seat>
#   effect: write
#   test: bin/gates/checks/problem-register-check.sh
#   reason: no door wrote the register; seats hand-edited it and reused an id (P-0026 twice) and left a row after the CHANGE LOG
# end card
#
#   problem.sh add <project> --what "<fault>" --evidence "<command>" --owner <seat>
#                  [--where <machine>] [--found YYYY-MM-DD] [--state open] [--plan <n>|none] [--guard <check>|none] [--id P-nnnn]
#   problem.sh move <project> <P-nnnn> --by <seat> [--state S] [--owner O] [--plan P] [--guard G] [--evidence E] [--why "<…>"]
#   problem.sh check <project>        # read-only: N true, ids unique, every row inside the block, evidence and owner present
#   problem.sh path <project>         # print the register's path
#
# The register: $YMIR_HOME/hodd/reports/problems/<project>.md — one TOON block
# row[N]{id,found,where,what,evidence,owner,state,plan,guard}, then a CHANGE LOG.
# Refused: a row with no evidence, no owner or no `what`; an id already used anywhere in the file; state=guard while
# guard is none; a move on an id carried by two rows. `add` touches no existing row (it inserts after the last one and
# makes N true); `move` changes its one row in place and records the change in the CHANGE LOG.
#
# Every write is one short window of the home door (RULES/50): home-sync.sh begin → edit → ship "<msg>" <the register>.
# Env: YMIR_HOME (via hoard-lib) · PROBLEM_HOME_SYNC (the home door; default bin/vault/home-sync.sh — a test points it
#      at a stub) · PROBLEM_NO_SHIP=1 (edit and stop; the caller ships — for a batch)
# Exit: 0 written · 1 refused · 2 usage · 3 the home door refused (the register was not touched, or not shipped)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PY="$SCRIPT_DIR/problem_register.py"
SYNC="${PROBLEM_HOME_SYNC:-$ROOT/bin/vault/home-sync.sh}"

usage() { sed -n '2,27p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; }

verb="${1:-}"
case "$verb" in
  -h|--help|"") usage; exit 0 ;;
  add|move|check|path) shift ;;
  *) printf 'error: unknown verb %s\nhelp: problem.sh add|move|check|path <project> …\n' "$verb" >&2; exit 2 ;;
esac
project="${1:-}"
case "$project" in
  ""|-*) printf 'error: name the project (problem.sh %s <project> …)\n' "$verb" >&2; exit 2 ;;
esac
case "$project" in
  *[!a-z0-9._-]*|.*) printf 'error: project %s is not a plain name ([a-z0-9._-])\n' "$project" >&2; exit 2 ;;
esac
shift

H=""
# shellcheck source=bin/vault/hoard-lib.sh
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root H 2>/dev/null
[ -n "$H" ] || H="${YMIR_HOME:-}"
[ -n "$H" ] && [ -d "$H" ] || { printf 'problem: no home resolved (set $YMIR_HOME) — nothing written\n' >&2; exit 1; }
REL="hodd/reports/problems/$project.md"
FILE="$H/$REL"

case "$verb" in
  path) printf '%s\n' "$FILE"; exit 0 ;;
  check) exec python3 "$PY" check --file "$FILE" --project "$project" ;;
esac

# THE HOME DOOR, BEFORE: the tree is current before the row is written, so the id is not one another seat
# already took on the heart.
if ! _b="$(bash "$SYNC" begin 2>&1)"; then
  printf 'problem: the home door refused begin — nothing written\n%s\n' "$_b" >&2
  exit 3
fi

python3 "$PY" "$verb" --file "$FILE" --project "$project" "$@"
rc=$?
[ "$rc" = 0 ] || exit "$rc"

[ "${PROBLEM_NO_SHIP:-0}" = 1 ] && { printf 'problem: written, not shipped (PROBLEM_NO_SHIP=1) — ship it: bin/vault/home-sync.sh ship "<msg>" %s\n' "$REL"; exit 0; }

case "$verb" in
  add)  msg="problems($project): file a fault (plan 424)" ;;
  move) msg="problems($project): move ${1:-a row} (plan 424)" ;;
esac
if ! _s="$(bash "$SYNC" ship "$msg" "$REL" 2>&1)"; then
  printf 'problem: written in the home but the door refused ship — ship it: bin/vault/home-sync.sh ship "%s" %s\n%s\n' "$msg" "$REL" "$_s" >&2
  exit 3
fi
printf 'problem: shipped through the home door\n'
