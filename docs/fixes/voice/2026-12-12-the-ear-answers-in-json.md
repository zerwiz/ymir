# voice · 2026-12-12 · The ear answers in JSON, so the hall can dictate through it

## What

Bilskirnir's composer dictation ran its own `whisper-cli` beside Rödd's ear (`bin/voice/ear.sh`): two speech
stacks on one machine, each with its own model path and flags. Plan 259 §15.9 track D says voice input goes
through Rödd's ear, never a second stack. The ear could not carry that load: on the binary road it printed only a
table with the words inside unescaped quotes, it had no language hint, and `--model` took only a short name.

## Why

The ear was written for voice notes read by an agent, where a table is enough. A program that puts the words into
a text box needs them exactly, quotes and commas included.

## The fix

`bin/voice/ear.sh` gains, on both roads:

- `--json` — one JSON object, `{"engine","model","language","text"}`, written by python's `json`, so any words
  survive;
- `--language xx` — a two-letter hint for a multilingual model; an English-only (`.en`) model is given none, and
  anything that is not two letters is dropped before it reaches a command line;
- `--model` — a name (`small.en`, looked up as `~/whisper.cpp/models/ggml-<name>.bin`) or a path to the `.bin`;
- `--cpu` — keeps `whisper-cli` off the card (`-ng`) for a seat that lends its card to the rail.

Without `--json` the table is as it was.

## Proof

`bin/voice/tests/test_ear_json.sh` — 10 passed, 0 failed (a stand-in `whisper-cli` that prints what it was
given). On heimdall, the real engine and Bilskirnir's test recording:

```
$ SNOTRA_WHISPER_BIN=~/whisper.cpp.src/build/bin/whisper-cli bin/voice/ear.sh ask-weather.wav --model small.en --cpu --json
{"engine": "whisper-cli", "model": "small.en", "language": "auto", "text": "Hey, can you look up the current weather in Tokyo for me? ..."}
```

## Where

`bin/voice/ear.sh`, `bin/voice/tests/test_ear_json.sh`. The caller: `zerwiz/bilskirnir`, the composer's dictation.
