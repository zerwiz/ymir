# Vexa on your own machine

**What it is.** One script that wires a local [Vexa](https://github.com/Vexa-ai/vexa) v0.12 install
to your own transcription and your own model. No paid key is needed. Containers carry
`ymir.owner` and `ymir.service=vexa` labels.

## What you need

- A Vexa checkout that Vexa's own installer has already raised (ports on loopback).
- Docker with Compose.
- For the online route, an OpenCode Go key in the vault as `OPENCODE_GO_API_KEY`.
- A model served on your machine with an OpenAI-compatible and an Anthropic-compatible door.
- That door's key in the vault, under the name `bin/model/rail-resolve.sh` gives (or `VEXA_LOCAL_KEY_NAME`).

## Use it

```sh
systems/snotra/services/vexa/vexa-local.sh render <vexa-checkout> --model <local-id> --online <online-id> --owner <name>
systems/snotra/services/vexa/vexa-local.sh up <vexa-checkout>
```

The owner name has no default: give `--owner` or set `YMIR_SEAT`. A model id that the catalogue
does not list is refused.

Transcription runs on the CPU (faster-whisper, `small` by default). The first start downloads the
model, about 500 MB.

## Which model answers

With `--online`, agent chat uses the online route, through the house's `OPENCODE_GO_API_KEY`. If that
route does not answer when you render, the local model is used and the script says `FALLBACK`. It
does not switch in the middle of a turn: run `render` and `up` again.

**What goes online.** Chat prompts and whatever the agent reads from its workspace, meeting
transcripts included. Sound and transcription stay on your machine. For a confidential meeting,
render with `--route local`.

## What works, and what does not yet

| Part | State on the first install |
|---|---|
| The API and the terminal | Works |
| Transcription of a sound file | Works |
| A bot joining a Jitsi room, recording and stopping | Joins and stops; the audio it captures is mostly silent |
| Agent chat on the online route | Works: about 5 to 6 seconds a turn (`qwen3.8-flash`) |
| Agent chat on a local model | Works, slowly: about 100 to 150 seconds a turn on a small GPU |
| Google Meet, Teams, Zoom | Not tried; each needs a real meeting with a host who admits the bot |

Vexa itself says Jitsi transcripts are not proven. Do not rely on Jitsi for meeting records.

## Sign in with your own issuer

If you run an OpenID Connect issuer (Dex, for example), Vexa's web page can use it:

```sh
systems/snotra/services/vexa/vexa-local.sh render <vexa-checkout> --model <local-id> --owner <name> --sign-in <https issuer> --sign-in-name <label>
systems/snotra/services/vexa/vexa-local.sh up <vexa-checkout>
```

Register a client `vexa` at the issuer with the return address `<page>/api/auth/callback/oidc`, and seal
its secret in the vault as `VEXA_OIDC_CLIENT_SECRET`. The issuer must send a verified email address.
This needs our small patch to Vexa's web page (`patches/terminal-oidc.patch`), which `up` applies and
builds. Check it again when you upgrade Vexa. **The first person to sign in becomes the administrator.**

### Use the sign-in gate you already have

Vexa on loopback cannot read your gate's cookie. Your issuer can ask the gate for it instead. Give the
issuer a connector that sits behind the gate (with Dex: an `authproxy` connector whose callback your
proxy guards), and name it:

```sh
systems/snotra/services/vexa/vexa-local.sh render <vexa-checkout> --model <local-id> --owner <name> --sign-in <https issuer> --sign-in-name <label> --sign-in-connector <id>
```

The page then goes straight to that connector. There is no click and no chooser. An unsigned browser
meets your gate's own sign-in, and a signed-in one comes straight back.

## One door for the house

`systems/snotra/services/vexa/meetings.sh` lists meetings, reads one, sends a bot to a link, stops it
and keeps the transcript in Snotra's record. It is what the house's other pages use. On the machine
that runs Vexa, name the engine once in `~/.config/ymir/vexa.env` (no key in that file):

```sh
VEXA_API_URL=<the engine's local address>
VEXA_KEY_NAME=<the key's name in the vault>
```

On another machine (the one that serves your web pages, for example), put one line there instead:
`VEXA_MACHINE=<the engine machine's fleet SSH name>`. The door then runs itself on that machine.

## Known traps

- Raise the stack with `up` above. Vexa's own `make all` leaves out the added file.
- A new user has no workspace until it is initialised (`POST /agent/workspace/init`). Chat fails
  until then.
- Do not remove a chat worker container by hand. The next turn hangs until the agent services restart.

## CHANGE LOG

- 2026-12-14 — errand vexa-whynot: first written, from the first install and its test (plan 427).
- 2026-12-14 — errand vexa-whynot: owner and model checks added, after the review of PR 1264.
- 2026-12-14 — errand vexa-whynot: the sign-in issuer and the meetings door added (plan 427).
- 2026-12-14 — errand vexa-behind-gimle-gate: the sign-in can go through the gate you already have (the operator's word on the test install).
