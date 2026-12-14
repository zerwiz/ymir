# Write and send an email

A template. Copy it into your own home and fill in each `<…>`.

## When to use

Somebody outside the house must be mailed.

## Before you start

- The mailbox is connected: `bin/mail/connect.sh status`.
- You have the recipient, the subject and the body.

## Steps

1. Draft through the letters gate: `systems/snotra/services/letters/mail-send.sh`.
2. Show the draft to the operator. Approval is bound to the exact text.
3. Send the approved draft. Never send by another road.

## Check it worked

- The provider lists the message as sent.
- The record of the send is in the home.

## If it fails

- A dead grant: `bin/mail/connect.sh google --check`, then sign in again.
- Refused by the gate: read its reason and fix the draft, never the gate.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
