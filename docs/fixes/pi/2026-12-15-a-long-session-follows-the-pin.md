# A long session follows the pin

**Date:** 2026-12-15 · **Component:** pi · **Plan:** 435 (P-0068, P-0123)

## What broke

`.ymir-root` records the release a pi session started on. After a flip, `ymir_errand` still ran the old release's
doors (P-0123), and the watcher's successor was seeded from the session's origin release (P-0068). A long-lived
session kept supervising and closing errands with old code.

## The fix

- `.pi/extensions/eindri.ts` asks the pin at call time: when the recorded root is a release on the pin's shelf,
  every errand door runs from the pin. A working tree or a checkout on another shelf stays its own.
- `.pi/extensions/gna-pi-watch.ts` picks the successor's root the same way, and passes
  `BROKK_ROOT_OVERRIDE=<pin>`, `BROKK_WATCH_ARM_SCRIPT=<pin>/bin/pi/syn-watch-arm.sh` and `cwd=<pin>`.

## Test

- `.agents/tests/pi-eindri-follows-pin.test.mjs` — a release-rooted session resolves to the pin.
- `.agents/tests/pi-watch-pin-successor.test.mjs` — the successor's root is the pin, not the origin release.
- Gate `a-long-session-follows-the-pin` runs both (bun; honest skip without it).

## CHANGE LOG

- 2026-12-15 — written with the fix.
