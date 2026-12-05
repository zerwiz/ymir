# Mail: the read sync never guesses a letter read

**Fixed 2026-12-05**, a rework of the read sync (`gna_import.py --sync-read`) before it merged.

## Why

The heart's audit found two cases in which the read sync wrote a `read` mark it could not stand behind:

- **A cut-off unread list.** Gmail's `is:unread` list is read up to a cap (5000). When the cap was reached, a
  message missing from the list was still taken as read, so a large unread mailbox would have been marked read
  wholesale.
- **His own unread mark.** The sync never took back a hand `read` mark, but it overrode a hand `unread` mark: a thread
  he marked unread in the house, and that Gmail calls read, was marked read again on every run.

## What changed

- When the unread list is truncated, the sync writes no `read` marks. `unread` marks still follow Gmail, because a
  message present in the list is unread.
- A thread whose newest mark is an `unread` that he made by hand (not `--by gmail`) keeps it until a new inbound letter
  arrives after it.
- `sync_read()` takes `truncated=` so the test can hand in a cut-off list.

## Tests

`bin/mail/tests/test_read_sync.py` gains two cases: a cut-off list marks nothing read, and his own unread mark is
never taken back. Both fail on the previous head. The test now passes 7/0, and `test_threads`, `test_gna`,
`test_headers` and the importer's self-test (13/13) pass unchanged.
