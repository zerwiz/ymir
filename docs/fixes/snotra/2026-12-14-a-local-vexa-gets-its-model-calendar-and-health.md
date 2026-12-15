# A local Vexa gets its chosen model, the house calendar and a health check

## What was wrong

- The chosen model plan wants a session header on each call. Vexa can send it from the chat harness only.
- Meetings needed a secret calendar link. Vexa refuses a feed on a private or loopback address.
- Nothing said whether the model, calendar, transcription and bot service worked.
- The dashboard's debug sign-in lets anyone who reaches it make an account with "test" in the address.
- The calendar reader cut a piped answer off at 64 KB, and its cache ignored the window asked for.

## What changed

- `systems/snotra/services/vexa/go-proxy.py`: adds the session header and the Go key.
- `systems/snotra/services/vexa/calendar-mirror.py`: keeps Vexa's planned meetings in step, auto-join off.
  It never deletes a meeting that was held, because that deletes its recording and transcript.
- `systems/snotra/services/vexa/vexa-services.sh`: the labelled user units and Vexa's custom endpoint.
- `systems/snotra/services/vexa/vexa-health.sh`: one command for the four parts.
- `tools/calendar/reader.mjs`: exits only after its answer is written.

## Proof

`python3 systems/snotra/tests/test_vexa_services.py`

## CHANGE LOG

- 2026-12-14 — written by errand vexa-make-it-work (kvasir).
