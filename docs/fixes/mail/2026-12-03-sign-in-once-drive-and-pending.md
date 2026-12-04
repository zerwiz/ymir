# Mail: one sign-in reads Google Docs, and status shows pending accounts

**Plan 398 (F2, F5, F6). Built and tested 2026-12-03.**

## Why

Reading one private Google Doc took an hour of sign-in pages. The connector's grant held mail and calendar only, so no
tool could read a Doc. `connect.sh status` showed only signed-in accounts, so an agent did not see that two accounts
were declared but never signed in. It asked the operator for console steps instead.

## What changed

| File | Change |
|---|---|
| `bin/mail/gna_connect.py` | `drive.readonly` is in `DEFAULT_SCOPES`, so the next sign-in carries it. `REQUIRED_SCOPES` keeps the four mail and calendar scopes. A grant missing only Drive still passes `setup --check`, with a line naming the command that adds it. |
| `bin/mail/gna_connect.py` | `status` lists each `pending:` account as `grant pending`, with `connect.sh setup --account <address>`. Pending rows are not measured, never fail status, and are kept out of the mail line's cache. |
| `bin/mail/gdoc.sh`, `bin/mail/gna_gdoc.py` | New door: a Google Doc, every tab, as text (Docs API, `includeTabsContent`) or .docx (Drive export), through the first account that can see it. |
| `docs/features/read-a-google-doc.md` | The how-to, the "look before you ask" steps and the browser fallback. |

## Proven

- `bin/mail/connect.sh --self-test`: 49 of 49 pass, including the new check that status lists a pending account with
  its command.
- `bin/mail/gdoc.sh --self-test`: 7 of 7. It reads a document id from a link with a tab and a query, reads every tab
  and child tab, and puts each table row on one line.

## Still owed

The operator publishes the OAuth app (it is in Testing), then signs in each account once more to add Drive. That is
the operator's click, not code.
