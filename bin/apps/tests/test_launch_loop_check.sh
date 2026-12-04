#!/usr/bin/env bash
# test_launch_loop_check.sh — the launch-loop check fails an unguarded hand-off and passes the rest (2026-12-03).
# Fenced: fake app folders under one temp dir; no real app is read.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CHECK="$ROOT/bin/apps/launch-loop-check.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/launch-loop.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
mk() { mkdir -p "$TMP/$1"; printf '#!/usr/bin/env bash\n%s\n' "$2" >"$TMP/$1/start.sh"; }

mk loop    'yapp="$HOME/.local/bin/ymir-app"; exec "$yapp" loop'
mk guarded 'if [ "${YMIR_APP_LAUNCHING:-}" = guarded ]; then xdg-open x; else exec ymir-app guarded; fi'
mk folder  'APP="${XDG_DATA_HOME}/ymir-apps/folder/current"   # names the folder, never calls the door'
mk comment '# ymir-app opens this window; nothing here calls it'
mkdir -p "$TMP/viayaml"; printf 'launch: run.sh\n' >"$TMP/viayaml/app.yaml"
printf '#!/bin/sh\nexec ymir-app viayaml\n' >"$TMP/viayaml/run.sh"

out="$(bash "$CHECK" "$TMP/loop" 2>&1)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'loop/start.sh:2' && ok "an unguarded hand-off fails, with its line" || bad "loop: rc $rc, $out"
bash "$CHECK" "$TMP/guarded" "$TMP/folder" "$TMP/comment" >/dev/null 2>&1 && ok "a guarded hand-off, a folder name and a comment pass" \
  || bad "a clean launcher failed: $(bash "$CHECK" "$TMP/guarded" "$TMP/folder" "$TMP/comment")"
bash "$CHECK" "$TMP/viayaml" >/dev/null 2>&1; [ $? = 1 ] && ok "the app.yaml launch: script is checked too" || bad "launch: script not checked"
XDG_DATA_HOME="$TMP/none" bash "$CHECK" >/dev/null 2>&1 && ok "the default scan runs over the tree's apps" || bad "the default scan failed"
exit "$fail"
