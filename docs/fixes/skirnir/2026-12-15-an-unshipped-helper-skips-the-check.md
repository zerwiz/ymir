# An unshipped helper skips the check

**Date:** 2026-12-15 · **Component:** skirnir · **Plan:** 435 (P-0117, P-0199)

## What broke

Skírnir's smoke demanded `~/.local/bin/kokoro-idle-stop.sh`. No install or update ships it: it existed only as a
hand-made file on one machine. On a second machine the seat serves speech, so the check ran each morning and went red.

## The fix

The smoke skips the idle-stop checks when the helper is absent, and says why: no install ships it. A seat that
serves no speech still skips every voice check (P-0117). The missing helper is the install's own test, not the
machine's health.

## Test

`systems/skirnir/tests/test_smoke_no_speech_seat.sh` (gate `skirnir-no-speech`): a no-speech seat skips, and a
speech seat with no shipped idle-stop also skips, both with zero failures.

## CHANGE LOG

- 2026-12-15 — written with the fix.
