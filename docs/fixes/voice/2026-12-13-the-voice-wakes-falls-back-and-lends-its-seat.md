# The voice wakes on connect, falls back to the CPU, and lends its seat

**Date:** 2026-12-13 · **Component:** voice

## What was wrong

1. The only engine ran on a CPU: about 18.6 s from the end of a sentence to the whole reply.
2. The idle watcher stopped the engine and nothing raised it when a window connected.
3. One pipeline, and an idle window held it: every other window was told the voice was busy.
4. On a machine with a card, a resident engine stopped the model rail's biggest preset from loading
   (measured: `cudaMalloc failed: out of memory`).

## What changed

- `bin/voice/voice-gate.py`: a gate on the voice port. It wakes the engine on connect, tries another seat's card
  first and falls back to its own engine, gives a quiet window's seat back and takes it again on speech (settings
  and last turns replayed), and tells the window which engine answered.
- `bin/voice/voice-card.py`: the model rail wins the card. No start while it loads or the card is short; an idle
  engine stops when it starts loading (`voice-idle.sh`); a held call moves on only when the model cannot fit beside it.
- `bin/voice/piper-serve.py`: Piper on the CPU, behind the engine's OpenAI-compatible TTS backend
  (`YMIR_VOICE_TTS=piper`).
- `voice-door.sh`: `can-host`, `gate [--install|--stop]`, `YMIR_VOICE_ENGINE_PORT`; `status` now reports the card
  it would really use (it said `cpu` on a seat set to the card).

## Measured (first sound and whole reply after the end of speech)

| engine | ear · mouth | stt | llm | tts first sound | e2e |
|---|---|---|---|---|---|
| CPU, 8 cores, before | small.en · Kokoro | 3.7 s | 3.0 to 4.2 s | 5 to 19 s | 18.6 to 20.1 s |
| CPU, 8 cores, after | base.en · Piper | 1.0 to 1.1 s | 2.2 to 2.5 s | 0.09 to 0.23 s | 4.6 to 5.5 s |
| 16 GiB card | small.en · Kokoro | 0.10 to 0.16 s | 2.4 to 4.7 s | 0.10 to 0.12 s | 3.7 to 6.2 s |

The model that thinks is now most of the wait. A cold wake on the card takes 12 to 21 s.

## Proved

`bin/voice/tests/test_voice_gate.py` and `test_voice_card.sh` (fake engines, card and rail). Live on a card seat:
cold wake, turns, the seat given back and taken again with the conversation remembered, two windows at once, and the
real page in headless Chromium with a recorded sentence as its microphone. The browser run caught that the gate did
not choose the `realtime` subprotocol, which drops every browser; it is fixed and tested.

**Not proved live:** the rail taking the card from a running engine (the rail was in use), and the road through the
public door, which needs this merged and on the pin.

## Repair on the same pull request

CI refused two things: the three new scripts did not answer `--help`, and the forward unit restarted without a start
limit. A limit on that unit would have left the road dead after five tries while the card seat slept. So the unit is
gone: the gate opens the ssh forward itself when a window asks, which also switches back at once. The gate's own unit
carries `StartLimitIntervalSec` and `StartLimitBurst`.
