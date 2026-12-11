#!/usr/bin/env bash
# cache: tree
# card:
#   id: script-hardening-guard
#   does: refuse a script in a hardened folder that can stop silently
#   when: hardened folder; silent stop ward; set -e without trap gate
#   run: bin/gates/guards/script-hardening-guard.sh --scan
#   effect: read
#   test: bin/gates/tests/test_script_audit.sh
# end card
# script-hardening-guard.sh — a script in a hardened folder stops loudly, or it does not ship (plan 389, phase 5).
#
#   script-hardening-guard.sh --check   judge the scripts this branch adds or changes in a hardened folder
#   script-hardening-guard.sh --scan    judge every script in every hardened folder
#
# The folders are listed in config/hardened-folders. A script there that runs under `set -e` must install an ERR
# trap (source bin/gates/loud-stop.sh right after `set -e`), and must parse. The finder is the plan 389 scan,
# bin/gates/script-audit.py, so there is one definition of a silent stop.
#
# Exit: 0 clean · 1 a finding · 2 usage.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
CODE="$ROOT"   # the ward's own tree: its libraries; ROOT becomes the repository judged
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"
cd "$ROOT" || exit 2

MODE="${1:---check}"
case "$MODE" in
  -h|--help) sed -n '2,19p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit 0 ;;
  --check|check) MODE=--check ;;
  --scan|scan) MODE=--scan ;;
  *) printf 'error: unknown flag %s\nhelp: bin/gates/guards/script-hardening-guard.sh [--check|--scan]\n' "$1" >&2; exit 2 ;;
esac

LIST="$ROOT/config/hardened-folders"
[ -r "$LIST" ] || { printf 'script-hardening-guard[1]{gate,result}:\n  "%s","no config/hardened-folders — nothing is hardened yet"\n' "$MODE"; exit 0; }
mapfile -t prefixes < <(grep -vE '^\s*(#|$)' "$LIST")

in_hardened() {
  local f="$1" p
  for p in "${prefixes[@]}"; do
    case "$f" in "$p"*) return 0 ;; esac
  done
  return 1
}

files=()
if [ "$MODE" = --scan ]; then
  while IFS= read -r f; do in_hardened "$f" && files+=("$f"); done < <(git ls-files '*.sh')
else
  base="$(git merge-base HEAD origin/main 2>/dev/null || true)"
  [ -n "$base" ] || { printf 'script-hardening-guard[1]{gate,result}:\n  "--check","no base to judge against — skipped"\n'; exit 0; }
  while IFS= read -r f; do
    case "$f" in *.sh) ;; *) continue ;; esac
    [ -f "$f" ] && in_hardened "$f" && files+=("$f")
  done < <(git diff --name-only --diff-filter=AM "$base" HEAD; git diff --name-only --diff-filter=AM)
fi

if [ "${#files[@]}" -eq 0 ]; then
  printf 'script-hardening-guard[1]{gate,result}:\n  "%s","clean — no script in a hardened folder to judge"\n' "$MODE"
  exit 0
fi
mapfile -t files < <(printf '%s\n' "${files[@]}" | sort -u)
findings="$(python3 "$CODE/bin/gates/script-audit.py" --root "$ROOT" --list all "${files[@]}" 2>/dev/null \
  | awk -F'\t' '$1=="errexit-no-trap" || $1=="syntax-error"')"
if [ -z "$findings" ]; then
  printf 'script-hardening-guard[1]{gate,result}:\n  "%s","clean — %s script(s) stop loudly"\n' "$MODE" "${#files[@]}"
  exit 0
fi
n="$(printf '%s\n' "$findings" | wc -l | tr -d ' ')"
printf 'script-hardening-guard[%s]{kind,where,what}:\n' "$n"
printf '%s\n' "$findings" | awk -F'\t' '{printf "  \"%s\",\"%s\",\"%s\"\n", $1, $2, $3}'
printf 'help: source bin/gates/loud-stop.sh right after `set -e` (see the header of bin/gates/loud-stop.sh)\n' >&2
exit 1
