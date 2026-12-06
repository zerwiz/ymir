# The note said float16 and the code said int8 — the ear and the tongue become settings

**Date:** 2026-12-06 · **Component:** voice · **Corrects:** `2026-12-05-the-ear-hears-swedish-and-answers-in-english.md`

## What was wrong

Three faults, found by the judge on pull request 1014, all in the same change:

1. **A note that did not match its code.** The 2026-12-05 note's *What changed* said the ear was
   `large-v3` at `int8_float16`. `voice-door.sh` kept `STT_COMPUTE` at `int8`; nothing set `float16`
   on the CPU path. The claim was never a measurement.
2. **One machine's ear became every machine's.** The same change made `large-v3` the default
   checkpoint. `large-v3` is several GB of weights and a per-turn cost a CPU-only seat cannot pay,
   and `model-sync.sh` still synced `small.en` — so a seat that pulled its models got a checkpoint
   the door no longer asked for, and a seat that started the door wanted one it had not pulled.
3. **A household's tongue was written into the fleet.** The system prompt said *always answer in
   English, understand Swedish, never switch*. That is one operator's decision, hard-coded into a
   door every fleet inherits (RULES/25), and the code's own comment named the household too.

## What changed

- **The ear defaults to the multilingual `small`, on the CPU, at `int8`** — the checkpoint every
  device can run. `large-v3` is a seat's own choice (`YMIR_VOICE_STT_MODEL`, in that machine's
  `~/.config/ymir/voice.env`), never the default. `float16` follows the card: `YMIR_VOICE_GPU=on`
  (or `YMIR_VOICE_STT_COMPUTE=float16`) is what sets it, and the header now says so.
- **`YMIR_VOICE_ANSWER_LANGUAGE` is the tongue it answers in**, default `auto`: answer in the
  language spoken to it, never switch mid-answer. A seat that wants one tongue pins it (`sv`,
  `English`, `en`) and the prompt follows. No language of any household is written into the door.
- **The prompt's operator name comes from the setting too** (`YMIR_VOICE_OPERATOR`), which until now
  was read into a variable the prompt never used.
- **`model-sync.sh` syncs the checkpoint the door is set to**: it reads `YMIR_VOICE_STT_MODEL` and
  then the machine's own `voice.env`, exactly as the door does, so a sync and a start can no longer
  name two different ears.
- **`status` states the ear and the tongue** (`small · cpu · int8 · tongue auto`, `answers in auto`),
  so what the door resolved is readable without reading its argv.

## Proof

- `bin/voice/tests/test_voice_door_dry_order.sh` (gate row `voice-door-order`): the default argv
  carries `small`, `auto` and `int8`; the neutral prompt clause is present and no language is
  hard-coded; `YMIR_VOICE_ANSWER_LANGUAGE=sv` pins the tongue; a machine's own `large-v3`/`cuda`
  wins over the default.
- Live, this seat: `voice-door.sh plan` carries `faster_whisper_stt_model_name small`,
  `gen_language auto`, `compute_type int8`, and the prompt reads *"Answer in the language he spoke to
  you in; never switch tongue mid-answer."*

## What an operator must do once

A seat that was running the `small.en` default should take the new weights over the network before
its next start — `bin/voice/model-sync.sh pull --only whisper` — or set `YMIR_VOICE_STT_MODEL` to the
checkpoint it really holds. `HF_HUB_OFFLINE=1` is set on the engine unit, so a missing checkpoint is
not silently downloaded.

## Rollback

Set `YMIR_VOICE_STT_MODEL=small.en` (or `large-v3` where the card pays for it) and
`YMIR_VOICE_ANSWER_LANGUAGE=English` in the machine's `voice.env`. No code change is needed.
