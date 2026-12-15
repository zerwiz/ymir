#!/usr/bin/env bash
# hlidskjalf-graphics-and-rest — plan 428: per-app graphics policy and a resting window.
hlidskjalf_graphics_rest_check() {
  bash "$ROOT/.agents/tests/graphics-policy.test.sh" || return 1
  if command -v bun >/dev/null 2>&1; then
    (cd "$ROOT" && bun test apps/hlidskjalf/tests/rest.test.ts)
  else
    echo "SKIP: no bun on this host — the window-rest test runs where bun is installed"
  fi
}
gate hlidskjalf-graphics-and-rest "a resting window polls slower, the graphics policy is per app, and graphics never repaint idle" hlidskjalf_graphics_rest_check
