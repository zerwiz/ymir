#!/usr/bin/env bash
# weave-features.sh — FEATURES.md is WOVEN from fragments, never hand-edited.
#
#   bin/records/weave-features.sh            re-weave FEATURES.md from its fragments
#   bin/records/weave-features.sh --check    exit 1 when FEATURES.md is stale
#   bin/records/weave-features.sh --install  seat the merge driver for this clone
#
# WHY (Þættir, plan 174; the Allfather 2026-11-03: *"FEATURES.md always colliding
# … do features.md to some kind of folder structure"*): FEATURES.md is the one
# document EVERY feature touches, so two branches always append to the same tail
# and git calls it a conflict. It is now generated:
#
#   docs/features/_catalogue/_header.md   the doctrine above the sections
#   docs/features/_catalogue/_sections.md the section order: <order> | <title> | <slug>
#   docs/features/_catalogue/entries/     ONE FILE PER ENTRY — the collision-free unit
#
# A new feature adds its OWN entry file (never an edit to a shared line), so two
# features in two branches touch two files and merge without a conflict.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'weave-features.sh — FEATURES.md is WOVEN from fragments, never hand-edited.'; exit 0 ;; esac; fi
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# --root DIR judges another checkout with THIS door's rules: the ward passes the repository it
# is judging, while the code and libraries stay in the door's own tree.
_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2-}"; shift 2 ;;
    --root=*) ROOT="${1#--root=}"; shift ;;
    *) _args+=("$1"); shift ;;
  esac
done
set -- "${_args[@]+"${_args[@]}"}"
CAT="$ROOT/docs/features/_catalogue"
OUT="${YMIR_WEAVE_OUT:-$ROOT/FEATURES.md}"   # plan 243 A: FEATURES.md is built, not versioned
[ -f "$CAT/_header.md" ] || { echo "weave-features: no header fragment" >&2; exit 2; }
[ -f "$CAT/_sections.md" ] || { echo "weave-features: no section order" >&2; exit 2; }

if [ "${1:-}" = "--install" ]; then
  # RELATIVE, never "$ROOT/...": .git/config is shared by every worktree and git runs a driver from the top of
  # the worktree that is merging. An absolute path seated whichever worktree ran the gates last; on 2026-12-10
  # it pointed into a rework worktree that was then reaped, so every merge's driver failed (seat-woven-driver.sh
  # learned the same on 2026-11-10).
  git -C "$ROOT" config merge.regenerate.driver \
    "bash bin/records/regenerate-on-merge.sh %O %A %B %L %P"
  printf 'seated merge.regenerate.driver for this clone\n'
  exit 0
fi

tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
cat "$CAT/_header.md" > "$tmp"
while IFS='|' read -r order title slug; do
  order="$(printf '%s' "$order" | tr -d ' ')"; title="$(printf '%s' "$title" | sed 's/^ *//;s/ *$//')"; slug="$(printf '%s' "$slug" | tr -d ' ')"
  case "$order" in ''|\#*) continue ;; esac
  printf '\n## %s\n' "$title" >> "$tmp"
  for f in "$CAT/entries/$order"-*.md; do
    [ -f "$f" ] || continue
    sed -n '4,$p' "$f" >> "$tmp"
  done
done < "$CAT/_sections.md"

# A HAND SECTION SURVIVES THE WEAVER (2026-11-20, RULES/06) — the same law bin/gates/inventory.sh
# follows: the generated body is written, and a `## CHANGE LOG` below the sentinel is carried
# through unchanged. One door owns the rule (bin/records/woven_tail.py), so a second weaver cannot
# get it a second way.
TAIL_DOOR="$ROOT/bin/records/woven_tail.py"
composed="$tmp"
if [ -f "$TAIL_DOOR" ] && [ -f "$OUT" ]; then
  composed="$(mktemp)"
  if ! python3 "$TAIL_DOOR" compose "$tmp" "$OUT" > "$composed" 2>/dev/null; then
    cp "$tmp" "$composed"
  fi
fi

if [ "${1:-}" = "--check" ]; then
  # plan 243 A: FEATURES.md is built, not versioned — when git does not track it, the check is
  # that the fragments weave (they just did), never a diff against a local copy.
  if ! git -C "$ROOT" ls-files --error-unmatch FEATURES.md >/dev/null 2>&1; then
    printf 'FEATURES.md is built, not versioned — the fragments weave (%s entries)\n' "$(ls "$CAT"/entries/*.md 2>/dev/null | wc -l)"; exit 0
  fi
  if cmp -s "$composed" "$OUT"; then printf 'FEATURES.md is current (%s entries)\n' "$(ls "$CAT"/entries/*.md 2>/dev/null | wc -l)"; exit 0; fi
  printf 'FEATURES.md is STALE — run bin/records/weave-features.sh\n' >&2; exit 1
fi
cp "$composed" "$OUT"
printf 'wove FEATURES.md from %s entries in %s sections\n' "$(ls "$CAT"/entries/*.md 2>/dev/null | wc -l)" "$(grep -c '^[0-9]' "$CAT/_sections.md")"
