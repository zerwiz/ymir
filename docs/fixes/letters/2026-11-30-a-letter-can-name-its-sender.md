# A letter can name its sender, and only one the mailbox may send as

**Component:** letters · `systems/snotra/services/letters/mail-send.sh` · **Plan:** 397 step 1 (in the operator's home)

## What was wrong

The letters door always sent as the connected account. There was no way to send as a second address the operator
owns. Setting a `From` line by hand would not have worked either: Gmail does not refuse an address it does not know.
It silently rewrites the sender to the account's own address, so the letter leaves under a name the operator did not
choose.

## What changed

- `mail-send.sh draft` takes `--from ADDR` or `--from "Name <ADDR>"`.
- Before drafting, the door reads the mailbox's own send-as list (`GET /users/me/settings/sendAs`, read only).
  The address must be the account's primary address or an alias Gmail lists as `accepted`.
- Anything else is refused, and the refusal names the addresses the mailbox may send as, plus any still waiting for
  confirmation.
- When no name is given, the alias's display name from Gmail is used.
- The `From` line is part of the draft's bytes, so the existing approval hash already covers it. An approved letter
  cannot change its sender afterwards.
- Without `--from`, nothing changes: the letter carries no `From` line and Gmail uses the account's default.

## Proof

- `bin/time/snotra/tests/test_outbound_gate.py` `MailGate.test_9_…`: an accepted alias is used with its display name,
  a hand-given name is kept, no `--from` adds no header, and an unknown or still-pending address is refused with the
  list. The whole file passes (17 tests).
- Live, read only, on the dev machine with `--dry-run`: the account's own address was accepted, and a second address
  not yet on its send-as list was refused with the list.

## Not done here

Adding a new address to the send-as list, or connecting a second mailbox, is plan 397's later steps.

## CHANGE LOG

- 2026-11-30 — review-mend: added missing heading for #984
