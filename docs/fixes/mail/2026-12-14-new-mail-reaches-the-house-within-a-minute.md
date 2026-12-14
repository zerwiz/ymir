# New mail reaches the house within a minute, and nothing hides behind the cursor

**Symptom.** New mail took up to fifteen minutes to arrive, and some letters never arrived at all: the mailbox held
more messages for the last two weeks than the store did.

**Cause.** The importer asked the mailbox only for mail newer than its high-water mark, which lives in machine state.
A row that never reached the store, or was lost from it, was behind the mark and was never asked for again. The mark
was also advanced before the rows were written.

**Fix.**

- A mark read also lists the last 14 days and fetches only the ids the store does not hold (`bin/mail/gna_import.py`).
  Lost rows come back on the next run.
- The same holds for an IMAP mailbox: one header per message says whether the store has it.
- The listing is never capped; `--max` bounds only what is fetched, oldest first.
- The mark moves after the write. A truncated read leaves it where it was.
- The poll measures the downtime before it reads, and a gap nobody has been told of outlives the runs after it.
- `bin/time/nornir-job-gna-mail.sh poll` is a fast look: import only, quiet when nothing is new, and the arm is told
  when mail arrived. One lock keeps the clock, the poll and a hand from reading at once. The door stays read-only.

**To seat it** (the home's own schedule, once the release is on the pin):
`@heart @every:1 bin/time/nornir-job-gna-mail.sh poll`, beside the 15-minute row.

**Proof.** `bin/mail/tests/test_cursor.py`.
