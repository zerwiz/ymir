# Borrow a mailbox grant

**What it is.** Only a seat with a mailbox grant can talk to the mail provider. A seat without one (a phone, a new
machine) can still send: it hands the letter to a seat that holds the grant, over the fleet road. The letter travels.
The token never does.

## What you need

- A road to the lending seat: `bin/fleet/fleet-status.sh` shows it. A phone raises its own with
  `bin/fleet/road-up.sh --role hand`.
- The lending seat is the heart, or else a dev seat, as the fleet registry names them. It holds a live grant and
  runs a Ymir release that has this door.

## The commands

They are the same as for a local letter.

```bash
systems/snotra/services/letters/mail-send.sh status
systems/snotra/services/letters/mail-send.sh draft --to partner@example.com --subject "Report" --body report.md
systems/snotra/services/approve/snotra-approve.sh approve <draft-id>
systems/snotra/services/letters/mail-send.sh send <draft-id>
```

## What you will see

A borrowed answer says so on the same line: `grant · door · borrowed from <seat>`.

You approve on the seat you are at. The approval is bound to the exact bytes. The lending seat checks the same hash
against the bytes it is about to send, and refuses if they differ.

## Limits

- Approving is your act. The command shows no preview; read the draft in the mailbox first.
- A draft made by borrowing stays on the seat that lent. Later commands go there.
- A meeting folder or a meeting record is read on your seat; only the verdict and the addresses travel.
- A seat that should send on its own can get its own grant: `bin/mail/connect.sh google`.
- `YMIR_MAIL_BORROW=off` turns borrowing off.

## If it does not work

| It says | It means | Do this |
|---|---|---|
| `REFUSED … <seat>: no road` | the seat did not answer over ssh | run the command the line names |
| `reached, holds no live grant` | the seat answered but cannot send | connect or renew its grant |
| `its release has no borrow door` | the seat runs an older Ymir | update that seat |
| `NOT APPROVED` / `STALE` | no word, or the letter changed | approve the draft again |
| `the letter MAY have left` | the road broke during the send | look in the lender's sent mail before approving anything |

## CHANGE LOG

- 2026-11-28 — written.
