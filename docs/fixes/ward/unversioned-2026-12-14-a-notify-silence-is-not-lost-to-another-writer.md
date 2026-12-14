## ward · unversioned · 2026-12-14 — a notify silence is not lost to another writer

Silences set in the evening read `silenced: 0` the next morning. `state/notify/state.json` was read and rewritten with
no lock: a sender that read a half-written file took it for empty and wrote that back.

### What changed

- `bin/notify/send.sh`: the silence verb and the dedupe step hold one lock across read, decide and write, and the file
  is replaced whole.

Test: `bin/notify/tests/test_silence_survives.sh` (20 silences at once; before the change the file ends unreadable).
