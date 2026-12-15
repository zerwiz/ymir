# The voice engine stays on the CPU beside a call on a dev seat

**Date:** 2026-12-15 · **Component:** voice

**What was wrong.** On a seat with `YMIR_VOICE_GPU=on` and the desk role `dev` (a seat whose card drives
the display), the operator's explicit `host --now` during a call sent the engine to the GPU, because the
`on` branch ran before the dev-seat rule. `bin/voice/tests/test_voice_beside_call.sh` proved it: the call's
card was shared with the engine instead of being left to the call's browser (plan 271).

**What changed.** `bin/voice/voice-door.sh`: when the desk role is `dev` and a call is held, the engine is
pinned to the CPU and the card is hidden even under `--now`. Without a call, `YMIR_VOICE_GPU=on` still puts
the engine on the card. `bin/voice/tests/test_voice_beside_call.sh` now forces the GPU branch with a
stand-in `nvidia-smi` and `YMIR_VOICE_GPU=on`, so the test bites on every seat rather than only where a
machine's `voice.env` happens to set the flag.

**Proved.** `bash bin/voice/tests/test_voice_beside_call.sh` — 6 checks, 0 failed (the old door fails
"host --now serves beside the call: CPU, card hidden"). Sibling voice tests still pass:
`test_voice_door_dry_order.sh` 14/14, `test_voice_door_old_card.sh` 18/18, `test_voice_card.sh` 15/15,
`test_voice_idle.sh` 6/6, `test_voice_gate.py` 26/26.
