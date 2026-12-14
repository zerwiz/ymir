# Vexa on your own machine

**What it is.** One script that wires a local [Vexa](https://github.com/Vexa-ai/vexa) v0.12 install
to your own transcription and your own model. No paid key is needed. Containers carry
`ymir.owner` and `ymir.service=vexa` labels.

## What you need

- A Vexa checkout that Vexa's own installer has already raised (ports on loopback).
- Docker with Compose.
- A model served on your machine with an OpenAI-compatible and an Anthropic-compatible door.
- That door's key in the vault, under `LLAMA_SWAP_API_KEY` or the name in `VEXA_LOCAL_KEY_NAME`.

## Use it

```sh
systems/snotra/services/vexa/vexa-local.sh render <vexa-checkout> --model <model-id> --owner <name>
systems/snotra/services/vexa/vexa-local.sh up <vexa-checkout>
```

Transcription runs on the CPU (faster-whisper, `small` by default). The first start downloads the
model, about 500 MB.

## What works, and what does not yet

| Part | State on the first install |
|---|---|
| The API and the terminal | Works |
| Transcription of a sound file | Works |
| A bot joining a Jitsi room, recording and stopping | Joins and stops; the audio it captures is mostly silent |
| Agent chat on a local model | Works, slowly: about 100 to 150 seconds a turn on a small GPU |
| Google Meet, Teams, Zoom | Not tried; each needs a real meeting with a host who admits the bot |

Vexa itself says Jitsi transcripts are not proven. Do not rely on Jitsi for meeting records.

## Known traps

- Raise the stack with `up` above. Vexa's own `make all` leaves out the added file.
- A new user has no workspace until it is initialised (`POST /agent/workspace/init`). Chat fails
  until then.
- Do not remove a chat worker container by hand. The next turn hangs until the agent services restart.

## CHANGE LOG

- 2026-12-14 — errand vexa-whynot: first written, from the first install and its test (plan 427).
