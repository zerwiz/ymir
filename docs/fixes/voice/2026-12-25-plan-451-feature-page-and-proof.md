# Plan 451 has its feature page, and its say and hear doors are proven live

**Date:** 2026-12-25 · **Component:** voice · **Found by:** the plan 451 build errand (check what is on main, then close what is left)

## What was missing

Plan 451's code reached main in pieces (lease and routing, sessions and say door in Ymir; house voice, phone settings and the conversation menu in the Rödd repo). No page under `docs/features/` told him what the whole did, and the say door had been proven only in tests.

## The fix

`docs/features/rodd-voice-everywhere.md` and its line in `docs/features/README.md`. No behaviour changed.

## Test

Documentation only. Existing tests run on main today: `test_voice_gate.py` 34/0, `test_voice_sessions.py` 17/0, `test_arm_voice.py` 11/0, `test_voice_idle.sh` 8/0, `test_kokoro_idle_stop.sh` 4/0, `test_voices.sh` 28/0. Live on heimdall: `say.sh --seat` for kvasir, forseti, havi and hoenir each answered from the card with its own voice (af_heart, af_bella, am_adam, bm_lewis), and `hear.sh` read one back correctly.
