# A seat with no mailbox grant borrows one, and says so

**Date:** 2026-11-28 · **Component:** snotra · **Found by:** a letter that could not leave the phone

## What broke

`mail-send.sh` on a seat whose vault holds no grant ended with `google credentials missing`. That reads like a broken
setup. It was an absent design: the grant lives on another seat, and nothing could reach it.

## The fix

- A new door, `mail-borrow.sh`: the letter's source travels over the fleet road to the heart or a dev seat (read from
  the fleet registry), whose own `mail-send.sh` drafts and sends it. No token travels. Arguments and files travel in
  an archive on stdin, never on the remote command line. A lender never borrows in turn.
- Every borrowed answer carries `grant · door · borrowed from <seat>`.
- The gate holds on both seats: the word is given and checked where the operator is; `snotra-approve.sh
  approve-bytes` on the lender accepts it only for the same content hash, and never renews a spent word. A road that
  breaks during a send spends the word and says the letter may have left.
- With no road, one line names it and the command that raises it. A seat with no way to borrow now says
  `no mailbox grant on this seat` and names `bin/mail/connect.sh google`.

## The test

`systems/snotra/tests/test_borrowed_grant.py`: two real homes, a stand-in ssh, the local mail server of the outbound
gate's tests. Not yet proven between two real machines.

## CHANGE LOG

- 2026-11-28 — written with the fix.
