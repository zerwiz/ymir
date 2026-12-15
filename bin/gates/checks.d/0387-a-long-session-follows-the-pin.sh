#!/usr/bin/env bash
# a-long-session-follows-the-pin — the extension doors and the watcher successor ask the pin at call time
# (plan 435 item 2; P-0068, P-0123). The tests need bun, as every pi extension test here does; without it
# they are an honest skip, never a pass.
if command -v bun >/dev/null 2>&1; then
  gate pi-errand-follows-the-pin "a release-rooted pi session runs the pin's doors at call time (P-0123)" \
       bash -c 'cd "$1" && bun .agents/tests/pi-eindri-follows-pin.test.mjs' _ "$ROOT"
  gate pi-watch-successor-takes-the-pin "the watcher successor is the pin's client, not the session's origin release (P-0068)" \
       bash -c 'cd "$1" && bun .agents/tests/pi-watch-pin-successor.test.mjs' _ "$ROOT"
else
  printf '  "%s","SKIP","%s"\n' a-long-session-follows-the-pin "no bun here — the pi extension tests did not run"
fi
