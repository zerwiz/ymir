#!/usr/bin/env bash
# cache: tree
# card:
#   id: card-guard
#   does: name every new door under bin/ that carries no capability card
#   when: new script without a card; card missing; capability card check
#   run: bin/gates/guards/card-guard.sh --check
#   effect: read
# end card
# card-guard.sh — a new door says what it does: a script this branch adds under bin/ carries a capability card (plan 385).
#
#   card-guard.sh --check     name every script this branch adds under bin/ with no `# card:` block (report-only)
#   card-guard.sh --enforce   the same, and exit 1 when one is found (YMIR_CARD_GUARD=enforce does the same)
#
# The card format is config/capability.schema.json; `bin/gates/capabilities.sh find "<words>"` searches the cards, so a
# door without one cannot be found by intent and gets written a second time. Report-only by default (plan 385:
# "report-only for now"); tests, libraries under */tests/ and generated INDEX files are not doors.
#
# Exit: 0 clean or report-only · 1 a door without a card under --enforce · 2 usage.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
CODE="$ROOT"   # the ward's own tree: its libraries; ROOT becomes the repository judged
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"
cd "$ROOT" || exit 2
MODE="${1:---check}"
case "$MODE" in
  -h|--help) sed -n '3,19p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit 0 ;;
  --check|check) [ "${YMIR_CARD_GUARD:-}" = enforce ] && MODE=--enforce || MODE=--check ;;
  --enforce) ;;
  *) printf 'error: unknown flag %s\n' "$1" >&2; exit 2 ;;
esac
base="$(git merge-base HEAD origin/main 2>/dev/null || true)"
[ -n "$base" ] || { printf 'card-guard[1]{gate,result}:\n  "%s","no base to judge against — skipped"\n' "$MODE"; exit 0; }
missing=()
while IFS= read -r f; do
  case "$f" in bin/*.sh|bin/*.py) ;; *) continue ;; esac
  case "$f" in */tests/*|*/test_*|*/__init__.py|*-lib.sh|*_lib.py) continue ;; esac
  [ -f "$f" ] || continue
  head -n 120 "$f" | grep -qx '# card:' || missing+=("$f")
done < <(git diff --name-only --diff-filter=A "$base" HEAD; git diff --name-only --cached --diff-filter=A; git ls-files --others --exclude-standard bin)
if [ "${#missing[@]}" -eq 0 ]; then
  printf 'card-guard[1]{gate,result}:\n  "%s","clean — every new door carries a card"\n' "$MODE"; exit 0
fi
printf 'card-guard[%s]{door,finding}:\n' "${#missing[@]}"
printf '  "%s","no capability card (# card: … # end card) — see config/capability.schema.json"\n' "${missing[@]}"
[ "$MODE" = --enforce ] && exit 1
printf 'card-guard: report-only — nothing is refused (YMIR_CARD_GUARD=enforce to refuse)\n' >&2
exit 0
