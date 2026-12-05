# Mail: the draft fix, mended after review

**Built 2026-12-05.**

## Why

The judge asked for two changes on the draft fix (PR #1006): its fix note described one private letter and quoted live
mailbox counts, which do not belong in a public repository (RULES/04, RULES/25), and `threads.sh` computed a `drafts`
count that nothing read (RULES/17).

## What changed

- `docs/fixes/mail/2026-12-05-a-draft-is-not-a-letter.md` says only "the newest out row in the store", with no letter
  and no counts.
- `bin/mail/threads.sh` no longer computes the unused `drafts` count; the filter that leaves DRAFT rows out is unchanged.

## Tests

`bin/mail/tests/test_read_sync.py` passes unchanged.
