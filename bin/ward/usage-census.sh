#!/usr/bin/env bash
# usage-census.sh — find what is built and not used (plan 416).
#
#   bin/ward/usage-census.sh                     print the census: bin/ doors nothing names, failed Ymir units
#   bin/ward/usage-census.sh write               write it to <home>/hodd/docs/status/usage-census.md, keeping
#                                                the verdicts already given, and name the NEW idle rows
#   bin/ward/usage-census.sh night               write, ship it to the home, and file ONE wake naming the new rows
#   bin/ward/usage-census.sh new [--base REF]    the gate at birth: a bin/ script this branch ADDS must have a
#                                                caller (default base origin/main; exit 1 when one has none)
#
# --repo DIR judges another tree. A list (INDEX.md), a test or a fix note is not a caller.
set -uo pipefail
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$HERE/../.." && pwd)"
mode=census base=origin/main
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    write|night|new|census) mode="$1" ;;
    --base) base="${2:?--base needs a ref}"; shift ;;
    --repo) ROOT="${2:?--repo needs a directory}"; shift ;;
    *) printf 'error: unknown argument %s\nhelp: bin/ward/usage-census.sh --help\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

out=""
if [ "$mode" = write ] || [ "$mode" = night ] || [ "$mode" = census ]; then
  . "$HERE/../vault/hoard-lib.sh"
  home=""; ymir_home_root home
  [ -n "$home" ] && out="$home/hodd/docs/status/usage-census.md"
  [ "$mode" = census ] || [ -n "$out" ] || { printf 'error: no home is seated — nothing to write\n' >&2; exit 1; }
fi

if [ "$mode" != night ]; then
  exec python3 -I "$HERE/usage-census.py" "$mode" "$ROOT" "$out" "$base"
fi

"$HERE/../vault/home-sync.sh" begin >/dev/null || exit $?
news="$(python3 -I "$HERE/usage-census.py" write "$ROOT" "$out" "$base")" || exit $?
"$HERE/../vault/home-sync.sh" ship "status: usage census" hodd/docs/status/usage-census.md >/dev/null || exit $?
n="$(printf '%s' "$news" | grep -c '^NEW')"
[ "$n" -gt 0 ] || exit 0
. "$HERE/../agents/eindri-wake-lib.sh"
state=""; hoard_state_dir state
EINDRI_STATE="${YMIR_STATE_DIR:-$state}" eindri_queue_wake \
  "usage census: $n new idle thing(s), give each a verdict in hodd/docs/status/usage-census.md" report
