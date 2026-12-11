#!/usr/bin/env bash
# reweave-owed.sh — weave, ONCE and from the merged tree, the registers a merge left owed.
#
# The merge driver (bin/records/regenerate-on-merge.sh) keeps our side of a conflicted woven document and
# writes its path to <git-dir>/WEAVE_OWED. This door runs each generator the owed paths need exactly once,
# stages the woven files it changed, and clears the debt. The post-merge hook calls it; after a merge that
# stopped on a real conflict, run it by hand once the merge is committed, then commit what it staged.
#
#   bash bin/records/reweave-owed.sh            # weave what is owed (nothing owed: says so, exit 0)
#   bash bin/records/reweave-owed.sh --check    # exit 1 when a reweave is owed, 0 when none is
#
# Exit: 0 woven or nothing owed · 1 a generator failed (the debt is kept) or --check found one · 2 usage.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac; fi
set -uo pipefail
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "reweave-owed: not inside a git working tree" >&2; exit 2; }
GD="$(git rev-parse --git-dir)"
OWED="$GD/WEAVE_OWED"
case "${1-}" in
  "") ;;
  --check) [ -s "$OWED" ] && { printf 'reweave-owed: owed — %s\n' "$(sort -u "$OWED" | tr '\n' ' ')"; exit 1; }; exit 0 ;;
  *) printf 'error: unknown flag %s\nhelp: reweave-owed.sh [--check]\n' "$1" >&2; exit 2 ;;
esac
[ -s "$OWED" ] || { echo "reweave-owed: nothing owed"; rm -f "$OWED"; exit 0; }

need_inventory=0; need_caps=0; need_features=0
while IFS= read -r p; do
  case "$p" in
    *FEATURES.md) need_features=1 ;;
    *capabilities.md|*capabilities/*.md) need_caps=1 ;;
    *INDEX.md|*README.md) need_inventory=1 ;;
  esac
done < <(sort -u "$OWED")

rc=0
cd "$ROOT" || exit 2
[ "$need_inventory" = 1 ] && { bash bin/gates/inventory.sh >/dev/null 2>&1 || { echo "reweave-owed: inventory.sh failed" >&2; rc=1; }; }
[ "$need_caps" = 1 ] && { bash bin/gates/capabilities.sh >/dev/null 2>&1 || { echo "reweave-owed: capabilities.sh failed" >&2; rc=1; }; }
[ "$need_features" = 1 ] && [ -x bin/records/weave-features.sh ] && \
  { bash bin/records/weave-features.sh >/dev/null 2>&1 || { echo "reweave-owed: weave-features.sh failed" >&2; rc=1; }; }
[ "$rc" = 0 ] || { echo "reweave-owed: the debt is kept in $OWED — fix the generator and run this again" >&2; exit 1; }

# stage only the woven documents the generators changed — never anything else in the tree
changed="$(git diff --name-only -- FEATURES.md bin/README.md bin/INDEX.md 'bin/*/INDEX.md' .agents/backend/README.md \
  .agents/assets/agents/capabilities.md '.agents/assets/agents/capabilities/*.md' 2>/dev/null)"
if [ -n "$changed" ]; then
  printf '%s\n' "$changed" | while IFS= read -r f; do git add -- "$f"; done
  printf 'reweave-owed: woven once from the merged tree and staged — commit them: %s\n' "$(printf '%s' "$changed" | tr '\n' ' ')"
else
  echo "reweave-owed: woven once from the merged tree; every register was already current"
fi
rm -f "$OWED"
exit 0
