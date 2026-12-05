# Mail: a draft is not a letter

**Built 2026-12-05.**

## Why

Checking the operator's sent mail against Gmail, the newest "out" row in the store turned out to be an unsent
**draft**. Gmail lists drafts beside sent mail, the importer stores them as `out` because the operator wrote them, and
`threads.sh` then read the thread as answered, or as waiting on the other side, when nothing had gone.

## What changed

`threads.sh` leaves rows labelled `DRAFT` out of the lanes. A draft that is later sent becomes a new Gmail message with
the `SENT` label, and that one counts. The store is not touched.

## Tests

`bin/mail/tests/test_read_sync.py::test_a_draft_is_not_an_answer`: an inbound letter followed by a draft stays in
*needs you*, counted as one message.
