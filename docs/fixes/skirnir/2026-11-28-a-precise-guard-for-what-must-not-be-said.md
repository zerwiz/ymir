# A precise guard for what must not be said

**Date:** 2026-11-28 · **Component:** skirnir · **Found by:** the operator: the assistant is too restricted

## What is wrong

The assistant is safe because it can do almost nothing. Its engine answers only from approved facts and refuses
actions. A remake needs a different safeguard: allow by default, refuse precisely.

## What changed

`systems/skirnir/services/outbound_guard.py` judges one message: secrets and addresses by code, the operator's
`never-say.yaml` for the rest, with a redact or hold verdict that cites the entry. It holds everything when the list
cannot be read. It logs the entry, never the text. A template list is `systems/skirnir/never-say.example.yaml`.

**Nothing calls it.** The engine, its four walls and the live bot are unchanged. Replacing the walls is a security
decision that is the operator's.

## The test

`systems/skirnir/tests/test_outbound_guard.py`: messages that must pass, messages that must be stopped, near-misses,
and a missing or malformed list.

## CHANGE LOG

- 2026-11-28 — written with the change.
