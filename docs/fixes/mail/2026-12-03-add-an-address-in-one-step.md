# Mail: add an email address in one step

**Plan 397, step 2 (the MX probe and `connect.sh add`). Built 2026-12-03.**

## Why

Adding a second mailbox meant knowing whether it was a Google account or an IMAP one, and then which command to run.

## What changed

`bin/mail/connect.sh add <address> [--check] [--no-browser]`. The road is measured, never chosen by hand:

| The address | Road |
|---|---|
| a Gmail or Googlemail address | Google sign-in (`setup --account`), with no lookup |
| a domain whose MX hosts are Google's | Google sign-in |
| a domain with other MX hosts | the IMAP road (`imap --address`; it asks for the app password) |
| a domain whose MX cannot be read | exit 3, and both commands are named; nothing is guessed |
| an address already connected | it says so, and changes nothing |

`--check` names the road and the next command, and changes nothing.

## Tests

`bin/mail/connect.sh --self-test`: two new checks. A Gmail address takes the Google road and names its command. An
unmeasurable domain is named as unknown, with both roads.

## Waits

The automatic test letter after a sign-in. A letter leaves only through the letters gate with the operator's word,
so it is a draft to himself at most. That needs his ruling.
