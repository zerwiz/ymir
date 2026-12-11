# The watch unit takes over from a detached arm

**Date:** 2026-12-11 · **Component:** engine · **Found by:** the features council, ruling of 2026-12-11

## What broke

`ymir-syn-watch.service` was `failed` (start-limit-hit). A client had seated a detached arm; the unit's `run` found its
lease, said `refusing` and exited 0; `Restart=always` did that ten times in twenty seconds.

## The fix

Under systemd, `watch run` asks a detached holder to stop and takes its place. Behind any other holder it stands by and
stays up. Outside systemd it still refuses (`src/ymir_runtime/watch.py`).

## The test

`src/ymir_runtime/tests/test_watch.py`: the takeover, and the stand-by that signals nobody.

## CHANGE LOG

- 2026-12-11 — written with the fix.
