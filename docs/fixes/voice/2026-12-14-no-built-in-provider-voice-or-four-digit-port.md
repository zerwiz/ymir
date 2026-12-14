# The new voice pieces name no provider or voice, and Piper has a five-digit port

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.** The card guard assumed one provider name, Piper assumed one voice file, and Piper and the gate's
example used four-digit ports (RULES/07, clauses A and C).

**What changed.**

- `YMIR_VOICE_PIPER_PORT` defaults to 22491; the example engine port behind the gate is 22492.
- `YMIR_VOICE_PIPER_MODEL` has no default. `voice-door.sh host` and `piper-serve.py` refuse when it is unset, and
  `status` says `VOICE-UNSET`.
- `voice-card.py` has no default provider. It reads the environment, else `voice.env`. When the rail asks for a key
  it does not have, `fits` refuses and names the setting.

**To set on a machine.** With a keyed rail: `YMIR_VOICE_HEAD_KEY_PROVIDER`. With `YMIR_VOICE_TTS=piper`:
`YMIR_VOICE_PIPER_MODEL`.

**Proved.** `bin/voice/tests/test_voice_card.sh` and `test_voice_gate.py`.
