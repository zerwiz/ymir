# Mail: what was read in Gmail reaches the house, and one message counts once

**Built 2026-12-05.**

## Why

The operator said the hall's mail panel did not follow his mailbox: letters he had read still showed as unread, and
some threads showed "2 msg" for one letter. Measured on the heart the same day:

- the store held **169 rows labelled UNREAD**, and Gmail said **every one of the 60 checked was read**. A row keeps
  the labels Gmail gave it at import, and nothing ever looked again;
- **158 Gmail ids were stored twice** (the header backfill re-wrote rows, as the append-only store is meant to), and
  `threads.sh` counted every row, so one letter read as two;
- the account had **sent nothing since 29 November**: the letters he sent came from another mailbox the house does not
  read. That is a missing account (`bin/mail/connect.sh add <address>`), not a code fault, and it is not fixed here.

## What changed

- **`gna_import.py --sync-read`** asks Gmail for every message that is still unread (one `is:unread` list, ids only).
  Per stored thread: if none of its messages is unread any more, it writes a `read` mark; if Gmail has an unread
  message in a thread the house calls read **and that read mark was written by the sync**, it writes `unread`. A read
  mark the operator made by hand is never taken back. Every mark goes through `handle.sh` with `--by gmail`, so the
  marks file keeps one writer and says who marked what. Gmail is not touched. IMAP accounts are skipped and say so.
- **`nornir-job-gna-mail.sh`** runs the sync after each account's import. A failed sync is a WARN, never a failed import.
- **`threads.sh`** keeps the newest row per (account, id) before it groups threads, the same rule `gna_store.latest()`
  already keeps. Lanes did not change on the heart (8 need you · 122 waiting); the message count fell from 764 to 606.

## Tests

`bin/mail/tests/test_read_sync.py` (no network, Gmail's unread set handed in): read in Gmail becomes a read mark by
gmail; a second run writes nothing; unread in Gmail takes back only the sync's own mark; a dry run writes nothing; the
lanes count a twice-stored message once and honour the sync's marks. `test_threads`, `test_gna`, `test_headers` and
the importer's self-test pass unchanged. Dry run against the real mailbox: Gmail unread 20 · 522 threads · 123 to mark read.
