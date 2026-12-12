#!/usr/bin/env bash
# docs-claims-guard.sh — Rule 27: a user-facing document may not name a road that is closed.
#
# Runs the claims checker over every document a USER reads: the README, every feature
# catalogue entry, the lore, and each feature how-to. It fails the push, which is the only
# place a stale instruction can still be stopped cheaply.
#
#   docs-claims-guard.sh check     # the ward (what guards.sh calls)
#
# Exit: 0 every claim resolves · 1 a claim does not · 2 usage.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
CODE="$ROOT"   # the ward's own tree: its libraries; ROOT becomes the repository judged
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"
CMD="${1:-check}"; shift || true
case "$CMD" in
  check|--version|-h|--help) ;;
  *) printf 'error: unknown command %s\nhelp: docs-claims-guard.sh check\n' "$CMD" >&2; exit 2 ;;
esac
[ "$CMD" = "check" ] || { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

# every document a user reads: the front doors, the field notes, and each feature how-to
# Scope (Rule 27): the documents that describe THIS tree, right now.
#   * docs/fixes/ are historical records — they name the world as it was, on purpose
#   * assets/reference/ is a vendored shelf of other projects' documents — judged by
#     their owners, not by us
#   * .agents/skills/ is named debt in the rule: 40 skill files still carry ~400 claims
#     from an upstream lineage, and a regex is not how those get repaired
files=("$ROOT/README.md")
# FEATURES.md left the tree (the catalogue replaced it); a repository that still has one is judged on it
[ -f "$ROOT/FEATURES.md" ] && files+=("$ROOT/FEATURES.md")
while IFS= read -r page; do files+=("$page"); done < <(ls "$ROOT"/docs/*.md 2>/dev/null)
while IFS= read -r page; do files+=("$page"); done < <(ls "$ROOT"/RULES/*.md 2>/dev/null)
while IFS= read -r page; do files+=("$page"); done < <(ls "$ROOT"/.agents/agents/*.md 2>/dev/null)

# the catalogue belongs to the repository being judged; one without a catalogue is judged on its pages
whole=()
[ -d "$ROOT/docs/features/_catalogue/entries" ] && whole=(--catalogue)
if out="$(bash "$CODE/bin/gates/checks/readme-claims.sh" --root "$ROOT" "${whole[@]+"${whole[@]}"}" "${files[@]}" 2>&1)"; then
  printf 'docs-claims-guard[1]{ward,result}:\n  "documentation","every claim resolves across the catalogue and %s other page(s)"\n' "${#files[@]}"
  exit 0
fi
printf '%s\n' "$out" | grep -E 'MISSING|^readme-claims' | tail -20
printf 'docs-claims-guard: a document names a road that is closed — fix it or waive it in writing (Rule 27)\n' >&2
exit 1
