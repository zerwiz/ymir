# business · 2026-12-12 · A draft from elsewhere is handed to the letters gate

## What

Plan 259 track D gives Bilskirnir draft blocks: a letter the agent drafts is shown as an editable block, and the
operator's edits go back to the agent as his words. Sending must go only through the letters gate. The gate took only
drafts the desk's own agent wrote into its outbox; nothing outside the desk could hand it one.

## Why

The gate was built for the business desk alone. A second sending road in Bilskirnir would have been a second gate.

## The fix

`letters.hand(cfg, text, source)` and `bin/business/desk.sh letter hand <file|-> [source]`:

- the draft needs exactly one address on `To:`, a `Subject:` and words, or it is refused by name;
- it is written to the desk's outbox, private (0600), with `DRAFT — not sent` and a `Handed-By:` line, under a
  dated name that never overwrites another draft;
- with `letters.mode: ask` it is offered at once (Gmail drafts, then the exact letter with two buttons); with the
  mode off nothing is written to Gmail, and the answer says so.

Handing never sends. Only the operator's yes, bound to the bytes he saw, sends.

## Proof

`python3 bin/business/tests/test_desk.py` — 48 tests, OK. Three new ones: a handed draft is shown like a desk draft
and leaves only on a yes; a draft with no address, two addresses, no subject or no words is refused and nothing is
written; handing while the mode is off writes nothing to Gmail.

## Where

`bin/business/letters.py`, `bin/business/desk.py`, `bin/business/tests/test_desk.py`,
`docs/features/the-business-desk.md`. The caller: `zerwiz/bilskirnir`, the draft block's "Hand to the letters gate".
