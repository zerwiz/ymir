#!/usr/bin/env bash
# shared-checks.sh — the delivery checks every repository shares (plan 391 phase 3).
# card:
#   id: shared-checks
#   does: refuse a change with no fix note, an empty pull request body, or a maker name or AI attribution line
#   when: shared CI checks; fix note check; pull request body check; adopt the delivery checks in another repo
#   run: bin/forge/shared-checks.sh fix-note <base> <head>
#   effect: read
#   test: bin/forge/tests/test_shared_checks.sh
#   reason: it judges another repository inside GitHub Actions; local-ci runs a repository's own commands and fixes.sh writes notes
# end card
#
#   shared-checks.sh fix-note <base> <head>                   a note is added or changed under docs/fixes/
#   shared-checks.sh pr-body <file>                           the body has a "## Summary" with words under it
#   shared-checks.sh attribution <base> <head> [<body-file>]  no maker name or AI attribution (RULES/53)
#
# Run in the repository being judged. .github/workflows/shared-delivery.yml calls it; so may a person.
# Exit: 0 pass · 1 refused · 2 usage, or a range that cannot be read (never a pass).
set -uo pipefail

usage() { sed -n '/^# end card/,/^set -uo/p' "$0" | sed '1d;$d; s/^# \{0,1\}//'; }
say() { printf 'shared-checks[1]{check,result}:\n  "%s","%s"\n' "$1" "$2"; }
range() {  # the two ends must both be readable
  git rev-parse --verify -q "$1^{commit}" >/dev/null && git rev-parse --verify -q "$2^{commit}" >/dev/null \
    || { say "$verb" "cannot read the range $1..$2" >&2; exit 2; }
}

verb="${1:-}"
case "$verb" in
  -h|--help) usage ;;
  fix-note)
    [ $# = 3 ] || { usage >&2; exit 2; }
    range "$2" "$3"
    notes="$(git diff --name-only --diff-filter=AMR "$2...$3" -- docs/fixes | grep -vE '(^|/)INDEX\.md$' || true)"
    [ -n "$notes" ] || { say fix-note "no fix note: add one under docs/fixes/<component>/" >&2; exit 1; }
    say fix-note "$(printf '%s\n' "$notes" | wc -l | tr -d ' ') note(s)" ;;
  pr-body)
    [ $# = 2 ] && [ -r "$2" ] || { usage >&2; exit 2; }
    words="$(python3 - "$2" <<'PY'
import re, sys
text = re.sub(r"<!--.*?-->", "", open(sys.argv[1], encoding="utf-8", errors="replace").read(), flags=re.S)
found = re.search(r"^##\s+Summary\b.*?$(.*?)(?=^##\s|\Z)", text, re.M | re.S)
print(len(found.group(1).split()) if found else 0)
PY
)" || exit 2
    [ "$words" -gt 0 ] || { say pr-body "no words under a '## Summary' heading" >&2; exit 1; }
    say pr-body "$words word(s) of summary" ;;
  attribution)
    [ $# -ge 3 ] || { usage >&2; exit 2; }
    range "$2" "$3"
    text="$(git log --format=%B "$2..$3")" || exit 2
    [ -z "${4:-}" ] || text="$text"$'\n'"$(cat "$4")"
    # the house's ONE matcher (RULES/53, bin/forge/maker-names.py): no second word list here
    hit="$(printf '%s\n' "$text" | YMIR_MAKER_CATALOG=0 python3 "$(dirname "${BASH_SOURCE[0]}")/maker-names.py" scan - --git-message)"
    case $? in 0) ;; 1) printf '%s\n' "$hit" >&2; say attribution "a model or harness name, or an AI attribution line: remove it" >&2; exit 1 ;; *) exit 2 ;; esac
    say attribution "clean" ;;
  *) usage >&2; exit 2 ;;
esac
