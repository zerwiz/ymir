# Mail: Done and Read have a door

**Built 2026-12-05.**

## Why

The command hall's mail rows had a **Done** button that called `bin/mail/handle.sh`. That file was never written, so
every Done was refused. **Read** was only a request handed to the arm holder. A thread the operator had dealt with by
phone stayed in *needs you* for months, and nothing in the house could say it had been read.

## What changed

- **`bin/mail/handle.sh`** is the door: `done <thread> [how…]`, `undo <thread>`, `read <thread>`, `unread <thread>`,
  `list [--json]`. Every mark is one JSON line appended to the home's `memory/mail/marks.jsonl`, under a lock. An undo is
  a new line, never a deletion. The store (`messages.jsonl`) is never touched, so an import cannot overwrite a mark.
- **`threads.sh` reads the marks** (`--marks FILE`, `YMIR_MAIL_MARKS`, or the home's file). A done mark closes the
  thread with `lane_reason: done` and gives `done_how` and `done_at`. A read mark clears `unread`. **A mark is a moment:**
  it holds only while no inbound letter is newer than it, so new mail reopens a done thread and makes a read one unread.
  The JSON gains a `marks` block: the file, its rows, and how many threads it closed.
- Read is the house's own mark. Gmail's UNREAD label is not changed, because the import's grant is read-only.

## Tests

`bin/mail/tests/test_threads.py`, class `OperatorMarks`: done closes and says how, undo reopens; read clears unread,
unread restores it; a newer letter reopens a done thread and makes it unread again; marks only append; a bad thread key
is refused and writes nothing. Every other test now pins an absent marks file, so none of them reads the home.
