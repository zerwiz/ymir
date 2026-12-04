# Read a Google Doc without a browser

## What it is

`bin/mail/gdoc.sh` reads a Google Doc, with every tab, through a Google account you have already signed in with
`bin/mail/connect.sh`. An agent can read a private document without opening a browser or meeting a sign-in page.

## What you need

- A Google account signed in through the connect door, with Drive read access. Sign-ins from before 2026-12-03 have
  mail and calendar only. Run `bin/mail/connect.sh setup --account <address>` once more to add Drive. Google keeps
  what was granted before.
- The Drive API and the Google Docs API enabled in the Google Cloud project that owns your OAuth client.

## Do it

```bash
bin/mail/gdoc.sh "https://docs.google.com/document/d/<id>/edit"            # every tab, as text
bin/mail/gdoc.sh <id> --account you@example.org                            # through one account
bin/mail/gdoc.sh <id> --format docx --out ~/Downloads/notes.docx           # the file itself
bin/mail/gdoc.sh --self-test
```

With no `--account`, every signed-in account is tried until one can see the document. A document with several tabs
prints each under a `===== <tab title> =====` line.

## Look before you ask the operator

Before an agent asks the operator for a sign-in or a console step, it does three things:

1. Run `bin/mail/connect.sh status`. It lists every account, including **pending** ones that were declared but never
   signed in, with the exact command that signs each one in.
2. Read the account register the status names (`register:`), the `pending:` rows included.
3. Name the OAuth app and the Google Cloud project it found, so the operator is asked about the right one.

## If it does not work

| What it says | What to do |
|---|---|
| `the grant lacks drive.readonly` | `bin/mail/connect.sh setup --account <address>`: one more sign-in adds Drive |
| `HTTP 403` or `HTTP 404` for every account | None of your signed-in accounts can see that document. Sign in the one that can. |
| `no Google account is signed in` | `bin/mail/connect.sh setup` |
| Google blocks the sign-in ("has not completed the verification process") | Your OAuth app is in Testing. Publish it (Google Auth Platform › Audience) or add the account as a test user. |

When no grant can read it, the fallback is your own signed-in browser. Open the document's address with
`/export?format=docx` in place of `/edit…`, for example `firefox --new-tab "<doc>/export?format=docx"`. The file lands
in Downloads.

## Limits

- Text export keeps paragraphs, tables and tab titles. It drops images and formatting. Use `--format docx` for the
  whole file.
- Google Docs only. A Sheet or Slides file is not read.

## CHANGE LOG

- **2026-12-03** — first written (plan 398 F2, F5 and F6).
