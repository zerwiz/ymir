# A sign-in shares the grant with every machine

**Component:** mail · `bin/mail/gna_connect.py` (`connect.sh google`, `setup`, `imap`)

## What was wrong

A sign-in wrote the mailbox's grant into this machine's copy of the vault and stopped there. Every other
machine had no grant of its own and borrowed one over the fleet road. A borrow needs the lender to be up,
so when the machine that signed in was off, no other machine could draft or send as that account.

## What changed

- Before the vault is written, the sign-in pulls the home (`bin/vault/home-sync.sh begin`), so the write never
  lands on a stale copy of the vault.
- After a successful Google or IMAP sign-in, it ships `hodd/secrets/platform.env.age` and
  `hodd/memory/mail/accounts.yaml` through `home-sync.sh ship`. Every machine that pulls the home then holds the
  grant itself. The vault file is age-encrypted; only machines holding the home's key can open it.
- A failed ship does not undo the sign-in. It is printed as `share: NOT shared`, with the one command to ship it by
  hand and the warning that only this machine can send until then.
- `YMIR_MAIL_SHARE_VAULT=off` keeps a grant on one machine on purpose. A home that is not a git repository is
  reported as having no fleet to share with.

## Proof

- `bin/mail/connect.sh --self-test`: 48 of 48. The new check runs a sign-in against a stand-in home road and proves it
  pulls first, then ships both paths, and says so in its output.
- `bin/mail/tests/test_gna.py` passes.

## Not done here

A machine only receives the grant when it pulls the home. The hourly pull (`bin/vault/home-sync-clock.sh
--install-timer`) is installed on the heart only; the other machines pull when a session edits the home.

## CHANGE LOG

- 2026-11-30 — review-mend: added missing heading for #986
