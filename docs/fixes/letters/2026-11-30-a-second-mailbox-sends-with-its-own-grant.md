# A second mailbox sends with its own grant

**Component:** letters · `systems/snotra/services/letters/mail-send.sh` · `bin/mail/gna_connect.py` ·
`bin/mail/gna_store.py` · **Plan:** 397 steps 1 and 2 (in the operator's home)

## What was wrong

`--from` could pick only a sender of the default mailbox. An address that is a mailbox of its own, such as one in a
second organisation, could not send: the door read one fixed set of vault keys. Connecting it had three more faults.

- `connect.sh setup --account` always used the house's OAuth client, even when the account's row named another.
- `connect.sh google --account A` stored whatever grant came back. Picking the wrong address on Google's page could
  replace another account's grant with one made by the wrong client.
- A row for an account that has not signed in yet reads as a dead mailbox: the status line turns red and the mail
  import tries to read it.

## What changed

- When `--from` names an account in the register, the door takes the token with that row's `grant`, `client` and
  `client_secret` keys, and checks the send-as list of that mailbox. A row that names the default keys, an alias and
  a letter without `--from` behave as before.
- The door records each such draft's account in the state folder (`ymir/mail-drafts/<draft-id>`). `raw`, `send` and
  `discard` read the record, so the approval hashes the right bytes.
- The door never falls back to another mailbox. It refuses a missing grant (naming the sign-in command), a register
  that cannot be read, an IMAP account, and a recorded account that left the register.
- A seat with no grant at all still borrows one over the fleet road, as before.
- The register may hold a `pending:` list. Such a row names an account's keys before its sign-in. Only the connect
  door and the letters door read it. The sign-in inserts the declared row and leaves the pending one in place.
- `connect.sh setup --account ADDR` uses the client keys that row names. The sign-in writes nothing when Google
  answers for another address, or when the account names a different client from the one used.
- `connect.sh status` reports a second account with the send scope as sendable through the gate with `--from`.

## Proof

- `python3 bin/time/snotra/tests/test_outbound_gate.py`: 23 tests pass. `SecondMailbox` uses a stand-in with two
  mailboxes, each opened only by its own grant: draft, raw, approve, send and discard, and every refusal.
- `bin/mail/connect.sh --self-test`: 47 of 47, including the pending row, the own-client setup and the wrong-address
  sign-in.
- `bin/mail/tests/` and `systems/snotra/tests/test_borrowed_grant.py` pass.

## Not done here

- No live sign-in and no live letter from a second mailbox: the sign-in is the operator's.
- `bin/mail/draft-age.sh` has not been taught the second mailbox's drafts.
- A draft of a second mailbox is known only to the seat that made it, or to the borrower of it. Another seat with its
  own grant cannot open it by id.
- An alias that exists only on a second mailbox's send-as list is not found through `--from`.

## CHANGE LOG

- 2026-11-30 — review-mend: added missing heading for #986
