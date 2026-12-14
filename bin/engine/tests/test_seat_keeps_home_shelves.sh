#!/usr/bin/env bash
# test_seat_keeps_home_shelves.sh — the home-shape migrations move nothing on a seat: a seat cannot ship a removal (P-0154). A temp home.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/hodd/memory/daily" "$T/hodd/workspaces/personal" "$T/svartalfaheim/work/workspace" "$T/hodd/data"  # retired-path-ok: the test builds the old shape the migrations act on
: >"$T/hodd/memory/runes_audit.md"
echo x >"$T/hodd/workspaces/personal/note.md"; echo y >"$T/svartalfaheim/work/workspace/d.md"  # retired-path-ok: the test builds the old shape the migrations act on
fail=0
for m in 0007-one-word-three-meanings 0026-life-and-state-out-of-hodd; do
  YMIR_HOME="$T" YMIR_HOME_DOOR=1 bash "$ROOT/.agents/migrations/$m.sh" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 3 ] && [ -f "$T/hodd/workspaces/personal/note.md" ] && [ -f "$T/svartalfaheim/work/workspace/d.md" ]; then  # retired-path-ok: the test builds the old shape the migrations act on
    printf 'ok - %s defers on a seat and moves nothing\n' "$m"
  else printf 'not ok - %s on a seat: exit %s\n' "$m" "$rc"; fail=1; fi
done
exit "$fail"
