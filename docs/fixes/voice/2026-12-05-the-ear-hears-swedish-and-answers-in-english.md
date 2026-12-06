# The ear hears Swedish and answers in English

**Date:** 2026-12-05 · **Component:** voice

## What was wrong

The operator reported that the voice did not understand Swedish, cut long sentences into pieces, and answered
several pieces at once. Five faults were measured:

1. `voice-door.sh` defaulted to the `small.en` Whisper checkpoint. An `.en` checkpoint transcribes every turn as
   English, whatever language is spoken.
2. A turn ended after 300 ms of silence, so a normal pause inside a sentence started a new answer.
3. A dead online head held the door for 180 s before the fallback chain was tried.
4. The head proxy was raised and then killed at once. It is `PartOf` the engine, and the door raised the proxy
   before it stopped the old engine, so the stop took the new proxy with it. The engine's warm-up then met a closed
   door (`APIConnectionError: Connection error`).
5. Two pipelines were raised for one window (a setting in the operator's own config, not in this repository).

## What changed

- The ear is `large-v3` (multilingual, `int8_float16`) with `--faster_whisper_stt_gen_language auto`.
- The system prompt says: understand Swedish, always answer in English, never switch mid-answer.
- Turn timing: `MIN_SILENCE_MS` 300 → 700, `REOPEN_MS` 400 → 600, `SMART_TURN_WAIT_MS` 500 → 1200.
- `head-proxy.py` gives up on an unreachable upstream after 20 s (`RODD_HEAD_UPSTREAM_TIMEOUT`).
- `voice-door.sh host` stops the old engine first, then raises the proxy.

## Proof

- The engine's argv carries `large-v3`, `auto`, `min_silence 700`, `smart_turn 1200` and one pipeline.
- A synthesised Swedish sentence was transcribed exactly, `language=sv` at 0.997 confidence.
- The same Swedish text sent through the live prompt was answered in English.

## Rollback

Set `STT_MODEL=small.en`, drop `--faster_whisper_stt_gen_language`, and restore the three timing values above. The
proxy cap and the stop-before-raise order need no rollback.

## Correction (2026-12-06)

*What changed* above claimed the ear was `large-v3` at `int8_float16`. The door's compute type stayed
`int8` — nothing set `float16` on the CPU path — and `large-v3` then became the default for every
machine, on the CPU, which no CPU-only seat can pay for; `model-sync.sh` still synced `small.en`.
The ear is now the multilingual `small` at `int8` by default (`float16` only where the label says the
card), the sync follows the configured checkpoint, and the answer tongue is a setting with a neutral
default instead of English written into the prompt. Corrected in
`2026-12-06-the-note-said-float16-and-the-code-said-int8.md`; judge items 1, 2 and 3 on pull request
1014.
