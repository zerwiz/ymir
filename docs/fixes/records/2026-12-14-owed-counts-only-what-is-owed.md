# records · 2026-12-14 — comms counts only what is owed

## Files
- `bin/records/comms.py`: `owed-close` / `owed-reopen` / `owed --closed` over an append-only
  `hodd/memory/comms/owed-closed.jsonl`; a `.source.md` beside its `.txt` is one letter; likely-sent letters print in
  their own `likely_sent` table; `owed_conversations()` drops what the mail desk closed by his mark or by evidence
- `bin/records/comms.sh`: the usage lines
- `bin/records/tests/test_comms.py`: five proofs
- `docs/features/messages-in-out-and-owed.md`

## Why
On one machine `comms.sh owed` listed 28 rows as waiting. Most had been sent, some were test leftovers, one letter was
listed in two forms, and no door could close any of them. Separately, the conversation count ignored the Done marks
that the mail desk honours.

## What changed
A closure names its reason and evidence and the hash of the file it closed, so a rewritten letter is owed again.
Nothing on a shelf is deleted. An approval cannot be closed as a letter. `answered-elsewhere` still does not end a
conversation, because the desk never counts it as a reply.

## Proof
`python3 -m unittest discover -s bin/records/tests -p 'test_comms.py'` → `Ran 23 tests … OK`.

## CHANGE LOG
- **2026-12-14** — Written with the change (errand `comms-triage`).
