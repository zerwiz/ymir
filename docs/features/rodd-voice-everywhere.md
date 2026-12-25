# Rödd's voice everywhere: one engine for every seat, and a phone that speaks Kokoro

## What it is

The house has one speaking and hearing engine: Whisper for the ear and Kokoro for the mouth, on the card seat's GPU.
Plan 451 makes everything use that one engine instead of a second one per machine.

- **A lost line re-opens by itself.** While a Rödd window is open, a session lease keeps the engine up, and Rödd
  re-opens a cut line for ten minutes. The conversation carries on.
- **The GPU first.** The voice door and every gate try the card seat's card, then the next seat, then the heart's CPU.
  The window says which one is answering.
- **A conversation is kept.** Each conversation is saved by date and title as it goes. **Continue an old
  conversation** in Rödd's menu lists them; picking one re-primes the engine with its last 12 turns.
- **Every arm holder has a voice.** Any seat can speak to you, or hear a recording, through the same engine.
  Each seat has one stable Kokoro voice that is never Rödd's. In Rödd's menu, **Talk to** picks which arm holder
  your words go to.
- **The phone speaks Kokoro.** The Android app plays the house voice; the phone's own voice is only the
  fallback, and the screen says when it is used. The phone's settings show only what a phone can do.

## The commands

| Command | What it does |
|---|---|
| `bin/voice/say.sh "<words>" [--seat NAME] [--voice V] [--out FILE] [--room]` | A seat speaks. Prints the WAV's path; the engine used is in the output (`card`, a fallback seat, or `heart`) |
| `bin/voice/hear.sh <audio>` | The engine turns a recording into words and prints them |
| `curl localhost:8890/gate/health` | Shows whether the gate can serve, which engine, and whether it is a fallback |

Exit codes of `say.sh`: 0 spoken, 1 no engine could answer, 2 usage.

## What you need

- A voice gate on the seat you speak from (`bin/voice/voice-gate.py`, port 8890).
- The card seat set in `~/.config/ymir/voice.env` (`YMIR_VOICE_CARD_HOST`, `YMIR_VOICE_CARD_PORT`).
- For the phone: the Rödd APK 0.5.3 or later, signed with the house key (runbook `hodd/docs/runbooks/android-apks.md`).

## Fallback order

1. The card seat's GPU. 2. A fallback seat, which starts its engine on connect and stops it when idle. 3. The heart's CPU.
If the card is stopped on purpose, the next seat answers; if that is stopped too, the heart does.

## CHANGE LOG

- **2026-12-25** — Hœnir (errand `plan451-build`): page written in the plan 451 build. Source: the plan, the two fix notes of 2026-12-15 and the live say/hear proof of this date.
