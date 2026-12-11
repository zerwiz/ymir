#!/usr/bin/env bash
# rules-compliance-guard.sh — a push proves the house's own rules were followed.
#
# Why this exists: RULES/ 01–46 are law, and until now a push was judged by wards that
# each knew ONE rule (numbering, weave, language, the ward's own list). Nothing asked the
# cheap universal questions every new document must answer:
#
#   R1  a NEW document carries its history            (RULES/06; home RULES/changelog)
#   R2  a new RULE names itself and is indexed        (RULES/README.md)
#   R3  a new document carries no internal address
#       and no plain-HTTP cross-host URL              (home RULES/network.md N1/N7; RULES/39)
#   R4  a new door is executable and has a shebang    (RULES/12, RULES/23)
#
# It judges the PUSH RANGE only (what this push adds), so a legacy tree is never
# re-litigated. Every refusal names file and line — a gate that prints a summary is a
# gate nobody can act on.
#
# Usage: rules-compliance-guard.sh [check] [BASE] [HEAD]
# Exit: 0 clean or clean-skip · 1 a rule is broken · 3 cannot determine the range
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'rules-compliance-guard.sh — a push proves the house'"'"'s own rules were followed.'; exit 0 ;; esac; fi
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
CODE="$ROOT"   # the ward's own tree: its libraries; ROOT becomes the repository judged
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"
cd "$ROOT" || exit 3

BASE="${2:-}"
HEAD="${3:-HEAD}"

if [ -z "$BASE" ]; then
  if git rev-parse --verify -q origin/main >/dev/null; then BASE=origin/main
  elif git rev-parse --verify -q main >/dev/null; then BASE=main
  else
    printf 'rules-compliance: SKIP — no base ref (fetch first); the range is UNVERIFIED\n'
    exit 0
  fi
fi
git rev-parse --verify -q "$BASE" >/dev/null || { printf 'rules-compliance: SKIP — base %s is unknown\n' "$BASE"; exit 0; }
# THE FORK POINT, NOT THE TIP (plan 339.1). `origin/main..HEAD` on a branch behind main lists what
# MAIN changed since the fork as well, reversed (a file main deleted reads as "added" here). The
# range a push adds starts where the branch left the base.
_mb=$(git merge-base "$BASE" "$HEAD" 2>/dev/null || true)
[ -n "$_mb" ] && BASE=$_mb

added=$(git diff --name-only --diff-filter=A "$BASE..$HEAD")
added_all=$(git diff --name-only --diff-filter=AM "$BASE..$HEAD")   # R5 reads added AND changed files
# A fork's sync is not the pusher's work (plan 272, fault 7). A collaborator who merges upstream's default branch
# "adds" hundreds of files he did not write; judging them charged him with faults that sit in upstream's own main.
# A file the push adds whose bytes are IDENTICAL to the same path on upstream's default branch is upstream's, and is
# subtracted. Upstream is `RULES_UPSTREAM_REF`, else the `upstream` remote's default branch; with neither, nothing is
# subtracted (a plain clone has no upstream, and then every added file is the pusher's).
UPSTREAM_REF="${RULES_UPSTREAM_REF:-}"
if [ -z "$UPSTREAM_REF" ]; then
  for _c in upstream/main upstream/master; do
    if git rev-parse --verify -q "$_c" >/dev/null; then UPSTREAM_REF=$_c; break; fi
  done
fi
if [ -n "$UPSTREAM_REF" ] && git rev-parse --verify -q "$UPSTREAM_REF" >/dev/null && [ -n "$added" ]; then
  kept=""; skipped=0
  while IFS= read -r _f; do
    [ -n "$_f" ] || continue
    _u=$(git rev-parse -q --verify "$UPSTREAM_REF:$_f" 2>/dev/null || true)
    _h=$(git rev-parse -q --verify "$HEAD:$_f" 2>/dev/null || true)
    if [ -n "$_u" ] && [ "$_u" = "$_h" ]; then skipped=$((skipped+1)); else kept="${kept:+$kept
}$_f"; fi
  done <<ADDED
$added
ADDED
  added="$kept"
  if [ "$skipped" -gt 0 ]; then
    printf 'rules-compliance: %s added file(s) are identical to %s, so they are upstream'"'"'s and not this push'"'"'s — not judged\n' "$skipped" "$UPSTREAM_REF"
  fi
fi

[ -z "$added" ] && [ -z "$added_all" ] && { printf 'rules-compliance[1]{state,detail}:\n  "clean","the push adds no new file"\n'; exit 0; }

fail=0
say() { printf 'rules-compliance[1]{file,line,rule,finding}:\n  "%s","%s","%s","%s"\n' "$1" "$2" "$3" "$4"; fail=1; }

# A template is a SHAPE, copied into a message; a changelog inside it would be copied too.
# Its history is the repository's. Exempt, with the reason written here.
# Letter templates are shapes for the same reason: an email skeleton cannot carry a CHANGE LOG without mailing it to
# the reader (plan 250 §7, 2026-11-11).
# Plan 272 (fault 8), four more classes whose history is kept elsewhere, each with its reason:
#   docs/fixes/*              a fix note IS the record of one change — its own history; a CHANGE LOG inside it records nothing
#   midgard/email-templates/* an email skeleton, a shape (same reason as the letter templates above)
#   assets/reference/*        reference copies of other projects' material; their history is theirs, not this tree's
#   bin/collab/kit/*          the kit copied into other repositories; it carries those repositories' laws, not this one's
is_shape() { case "$1" in .agents/templates/*|systems/snotra/services/letters/templates/*|docs/fixes/*|midgard/email-templates/*|assets/reference/*|bin/collab/kit/*) return 0 ;; *) return 1 ;; esac; }
is_meta() { case "$1" in RULES/README.md|docs/features/_catalogue/*|bin/README.md|.agents/backend/README.md|FEATURES.md|*/plans/README.md) return 0 ;; *) return 1 ;; esac; }

# R1 — a NEW document carries its history.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in *.md) ;; *) continue ;; esac
  # A symlink is a LINK, not a document (Rule 02): the harness agent dirs are links into
  # .agents/agents/, and judging the target twice — once as a link, once as itself — reports
  # a history the target either has or does not, in a place that cannot hold one.
  [ -L "$f" ] && continue
  is_meta "$f" && continue
  is_shape "$f" && continue
  grep -qiE '^#+ *change[ -]?log' "$f" 2>/dev/null || \
    say "$f" "-" "RULES/06 · append-only" "a new document has no CHANGE LOG section"
done <<EOF
$added
EOF

# R2 — a new RULE names itself and is indexed.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in RULES/[0-9][0-9]-*.md) ;; *) continue ;; esac
  base=$(basename "$f"); num=${base%%-*}
  head=$(sed -n '1p' "$f")
  case "$head" in
    "# $num "*) ;;
    *) say "$f" "1" "RULES/README" "the first line must be '# $num — <title>' (found: ${head:0:60})" ;;
  esac
  grep -qF "$base" RULES/README.md 2>/dev/null || grep -qF "$num" RULES/README.md 2>/dev/null || \
    say "$f" "-" "RULES/README" "a new rule is not named in RULES/README.md"
done <<EOF
$added
EOF

# R3 — no internal address, no plain-HTTP cross-host URL in what this push ADDS.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in *.md|*.yml|*.yaml|*.json|*.example|*.sh|*.py) ;; *) continue ;; esac
  is_meta "$f" && continue
  # a ward that SEARCHES for a pattern is not a document that carries one
  case "$f" in bin/gates/guards/*) continue ;; esac
  tmp=$(mktemp)
  git diff -U0 "$BASE..$HEAD" -- "$f" 2>/dev/null | grep '^+' | grep -v '^+++' >"$tmp" || { rm -f "$tmp"; continue; }
  while IFS= read -r hit; do
    say "$f" "added" "RULES/39 · network N1/N7" "address or plain-HTTP URL in a new line: ${hit:0:90}"
  # an XML namespace (xmlns=) is an identifier that is never fetched, and 169.254.x.x (the cloud metadata address) is the fixed
  # link-local metadata address inside any cloud machine — neither is a house address (2026-11-12).
  # `.local` is an mDNS name only when it ends a host; `~/.local/share` is the XDG data path (2026-11-12)
  # `.env.local` is the house's own env FILE, not an mDNS host: every new document that named
  # `$YMIR_HOME/.env.local` was refused (measured 2026-11-14, plan 275 item 22) because the regex
  # read the filename's second half as a hostname. A filename is excluded; a `host.local` is not.
  # A QUOTED `.local` is an XDG path component too (2026-12-10, PR #1035): `Path.home() / ".local" / "state"`
  # ends the token with a quote, so `\.local\b([^/]|$)` read the XDG directory as a hostname. Only a quote
  # on BOTH sides is excluded — `"printer.local"` keeps its word before the suffix and is still refused.
  done < <(grep -nE '(\b192\.168\.[0-9]+\.|\b10\.[0-9]+\.[0-9]+\.[0-9]+|\.local\b([^/]|$)|http://)' "$tmp" 2>/dev/null \
             | grep -vE '127\.0\.0\.1|localhost|<[a-z-]+>' \
             | grep -vE 'xmlns(:[a-z]+)?=|<!DOCTYPE|http://169\.254\b' \
             | grep -vE 'http://\$\{?[A-Za-z_]+' \
             | grep -vE '\.env\.local([^/]|$)' \
             | grep -vE "[\"']\.local[\"']" \
             | grep -vE "http://%s|http://\{host\}|http://\{h\}|f\"http://" | head -20)   # a format/f-string host is not an address
  rm -f "$tmp"
done <<EOF
$added
EOF

# R4 — a new door has a shebang and is executable.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in bin/*.sh|systems/*.sh|tools/*.sh|scripts/*.sh|bin/*.py|systems/*.py|tools/*.py) ;; *) continue ;; esac
  head -1 "$f" | grep -qE '^#!' || say "$f" "1" "RULES/12 · RULES/23" "a new door has no shebang"
  [ -x "$f" ] || say "$f" "-" "RULES/12 · RULES/23" "a new door is not executable (chmod +x)"
done <<EOF
$added
EOF

# R5 — Atlas is a separate project: the whole word "atlas" is not added to Ymir (RULES/58).
# Whole word only, so "Atlassian" (Jira) is not a hit. Law and history that must NAME it are exempt:
# a fix note records what it fixed, a rule names what it forbids, and a ward searches for it.
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "$f" in docs/fixes/*|RULES/*|bin/gates/guards/*|bin/gates/tests/*) continue ;; esac
  case "$f" in *.md|*.yml|*.yaml|*.json|*.example|*.sh|*.py|*.ts|*.tsx|*.js) ;; *) continue ;; esac
  hit=$(git diff -U0 "$BASE..$HEAD" -- "$f" 2>/dev/null | grep '^+' | grep -v '^+++' | grep -iwm1 'atlas') || continue
  [ -n "$hit" ] && say "$f" "added" "RULES/58 · Atlas is not Ymir" "the word 'atlas' in a new line: ${hit:0:90}"
done <<EOF
$added_all
EOF

if [ "$fail" = 0 ]; then
  n=$(printf '%s\n' "$added" | grep -c . || true)
  printf 'rules-compliance[2]{state,added,range}:\n  "clean",%s,"%s..%s"\n' "${n:-0}" "$BASE" "$HEAD"
fi
exit "$fail"
