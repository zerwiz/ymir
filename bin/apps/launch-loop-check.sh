#!/usr/bin/env bash
# launch-loop-check.sh — no app's launcher hands back to ymir-app without honouring the launch mark (2026-12-03).
#
# ymir-app runs an app's start.sh (or its app.yaml `launch:` script). When that script calls ymir-app again for
# its window, each execs the other forever unless the script honours YMIR_APP_LAUNCHING — measured on a dev box:
# two such loops, about 160 bash and curl a second each, load 16 to 20. ymir-app now refuses the second round
# itself; this check keeps the app side honest too, so the loop needs two faults to come back, not one.
#
# A launcher FAILS when a line that is not a comment calls `ymir-app` (a word, not the `ymir-apps/` folder)
# and the file never names YMIR_APP_LAUNCHING.
#
#   launch-loop-check.sh                 the installed homes (${XDG_DATA_HOME:-~/.local/share}/ymir-apps/*/current)
#                                        and the tree's apps/*
#   launch-loop-check.sh <dir>…          just these app folders
#
# Exit: 0 clean · 1 a launcher hands back unguarded · 2 wrong usage.
# card:
#   id: launch-loop-check
#   does: check every app launcher for an unguarded hand-off back to ymir-app (the launch loop)
#   when: an app launcher loops back into ymir-app; check launchers honour the launch mark
#   run: bin/apps/launch-loop-check.sh [<app dir>…]
#   effect: read
#   test: bin/apps/tests/test_launch_loop_check.sh
#   reason: ymir-app's guard covers its own side; nothing looked at the app side, which lives outside this tree
# end card
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'launch-loop-check.sh — no app launcher hands back to ymir-app without honouring the launch mark.'; exit 0 ;; esac; fi
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

dirs=()
if [ $# -gt 0 ]; then
  dirs=("$@")
else
  for d in "${XDG_DATA_HOME:-$HOME/.local/share}"/ymir-apps/*/current "$ROOT"/apps/*; do [ -d "$d" ] && dirs+=("$d"); done
fi

fail=0 seen=0
for d in "${dirs[@]}"; do
  files=("$d/start.sh")
  if [ -f "$d/app.yaml" ]; then
    l="$(sed -nE 's/^launch:[[:space:]]*//p' "$d/app.yaml" | head -1)"
    [ -n "$l" ] && files+=("$d/$l")
  fi
  for f in "${files[@]}"; do
    [ -f "$f" ] || continue
    seen=$((seen+1))
    hit="$(grep -nE 'ymir-app([^s_.-]|$)' "$f" | grep -vE '^[0-9]+:[[:space:]]*#' | head -1)"
    [ -n "$hit" ] || continue
    if ! grep -q 'YMIR_APP_LAUNCHING' "$f"; then
      printf 'FAIL  %s:%s — calls ymir-app but never honours YMIR_APP_LAUNCHING: when ymir-app launched it, open the window here instead\n' \
        "$f" "${hit%%:*}"
      fail=1
    fi
  done
done
[ "$fail" = 0 ] && printf 'ok    %s launcher(s): none hands back to ymir-app unguarded\n' "$seen"
exit "$fail"
