# Nanna's own memory

Nanna, the voice in Rödd, keeps what she learns and finds it again in a later conversation.

## By voice

- "Remember that I drink tea, not coffee." She keeps it with `remember_own`.
- "What do you know about me and coffee?" She searches with `recall_own`.

Each memory is a lesson, a fact, a preference, a person or a machine. A lesson she sends to the well is kept here
too. She never keeps a password, key or token.

## By hand

```bash
bin/records/nanna-memory.sh list
bin/records/nanna-memory.sh search "coffee"
bin/records/nanna-memory.sh add "Tea, never coffee." --kind preference
bin/records/nanna-memory.sh correct <id> "Tea in the morning, coffee never."
bin/records/nanna-memory.sh forget <id>
```

`seed` fills the store from the memory sheet and from what the voice had already sent to the well. Running it
again adds nothing twice.

## Where it lives

`hodd/memory/rodd/memories.jsonl` in the home is the record. It is append-only and travels between machines. The
search index `nanna-memory.db` is rebuilt from it on each machine. A forgotten memory is returned by no door; its
old line stays in the log.

## CHANGE LOG

- **2026-12-14** — Eindri (nanna-memory-and-chatbox): first written, for the approved plan 20261214T162519.
