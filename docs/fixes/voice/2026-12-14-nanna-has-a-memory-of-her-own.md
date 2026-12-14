## voice · unversioned · 2026-12-14 — Nanna has a memory of her own

### Why

What the voice learned was kept in a sheet written by hand, and by another seat, because she had no store she
could write herself. The sheet is not searchable and nothing read it back in a new conversation.

### What changed

- `bin/records/nanna_memory.py` keeps her memories: an append-only log, `hodd/memory/rodd/memories.jsonl`, with a
  SQLite full-text index beside it that is rebuilt on each machine and never tracked.
- Two voice tools, `remember_own` and `recall_own`, serve it to Rödd through the toolbox she already uses.
- A lesson sent to the well with `remember` is also kept in her store.
- `bin/records/nanna-memory.sh list|add|search|correct|forget|seed` reads and corrects it by hand.
- A write shaped like a key, token or password is refused, and its words are kept out of the activity log.
  The store opens nothing on the secrets shelf and nothing in the vault.

### Proof

`python3 bin/records/tests/test_nanna_memory.py` — keep and find across sessions, correct, forget, refusal of
secrets, seeding, and both tools through `execute_tool`.
