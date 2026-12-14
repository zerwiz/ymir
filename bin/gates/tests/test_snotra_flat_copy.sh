#!/usr/bin/env bash
# test_snotra_flat_copy.sh — the ear's doors must start from the flat ~/.fleet copy the fleet step makes,
# not only from the tree (plan 147). Copies exactly the files bin/fleet/fleet-ensure.sh lists into an empty
# folder and sources each door's own stop-hook lines there.
set -u
ROOT="$(CDPATH='' command cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FLAT="$T/a/b/c/d/.fleet"; mkdir -p "$FLAT"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }

# the fleet step's own list: every quoted repo path between "for rel in" and "; do" that carries the ear
list="$(awk '/for rel in/{b="";on=1} on{b=b $0 "\n"} on && /; do$/{on=0; if (b ~ /snotra-detect/) printf "%s", b}' "$ROOT/bin/fleet/fleet-ensure.sh" \
  | grep -oE '"[^"]+\.sh"' | tr -d '"')"
[ -n "$list" ] || bad "no flat-copy list found in bin/fleet/fleet-ensure.sh"
for rel in $list; do cp "$ROOT/$rel" "$FLAT/" || bad "listed file is missing: $rel"; done

for n in capture detect live; do
  door="$FLAT/snotra-$n.sh"
  { printf 'set -euo pipefail\n'; grep -E '^(_ls=|\[ .*_ls/loud-stop\.sh)' "$door" | sed "s|\${BASH_SOURCE\[0\]}|$door|g"
    printf 'declare -F _loud_stop >/dev/null\n'; } > "$T/$n.sh"
  if out="$(HOME="$T/home" bash "$T/$n.sh" 2>&1)"; then ok "snotra-$n: the stop hook loads from the flat copy"
  else bad "snotra-$n: flat copy does not load the stop hook: $out"; fi
done
exit "$fail"
