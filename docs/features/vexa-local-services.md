# Vexa on your own machine: model, calendar, address and health

Four small services sit beside a local Vexa. They are installed with one command.

```
bash systems/snotra/services/vexa/vexa-services.sh install <vexa-checkout> --owner <name> --email <your Vexa sign-in> --model <opencode-go model>
```

Run it from the pin: the units remember the code tree and your home.
Your Go key is read from the vault (`OPENCODE_GO_API_KEY`) and is never written into a unit.
Vexa's own ports are read from its `.env`.

Add `--door-allow <tailnet machine>` to serve the dashboard to the machine that runs your login gate.
Add `--public-url https://<name>` once your sign-in issuer accepts the callback at that address.

## The model

Vexa's agent can run on an OpenCode Go plan. The plan wants a session header that Vexa cannot send.
A small door on your machine adds it. Vexa holds only a local token, not your Go key.
The door listens on this machine and on the gateway address of Vexa's own docker network.

The door's port is `VEXA_GO_PROXY_PORT`. A later install keeps the one it has.
`OPENCODE_GO_ANTHROPIC_URL` changes the Go address.

### Confidential meetings

This install sends Vexa's chat and meeting model **online**, meeting transcripts included.
A Vexa that answers on a local model, for example after `vexa-local.sh ... --route local`, is refused.
Nothing is changed. Add `--online` only if you want its chat and meetings to leave this machine.

## The calendar

Meetings with a Meet, Zoom or Teams link in the next 30 days appear in Vexa under Today.
They come from your house calendar, every ten minutes. There is no secret calendar link to copy.
**Auto-join is off** on every meeting. Turn it on in Vexa for the meetings you want; it stays on.
Vexa's "No calendar connected" card stays, because Vexa's own calendar feed is not used.

## The address

With `--door-allow`, the dashboard also listens on your machine's tailnet address.
Only the machine you name may connect. Vexa's password-less "test" email sign-in is refused there.
Put your own login gate in front of it.

## Health

```
bash systems/snotra/services/vexa/vexa-health.sh
```

It prints one line each for model, calendar, transcription and bots. It sends no bot to any meeting.

## CHANGE LOG

- 2026-12-14 — written by errand vexa-make-it-work (kvasir).
- 2026-12-15 — errand rework-1281-5a8f090: ports, vault key, home and `--online` for local-model installs; why: the review of PR 1281.
