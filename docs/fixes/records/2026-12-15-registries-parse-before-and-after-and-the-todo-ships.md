**Component:** records (`bin/records/`)

**What changed:** `registry_guard.py` parses a YAML registry before and after a write and writes atomically, refusing a file that would stop loading. `projects.sh add` inserts the new row under the `projects:` key (before the next top-level key, never at EOF) and validates; `project_clone.set_clone` and `project_copies.save_ledger` validate too. The to-do door (`todo_file.py`) ships its write through `home-sync.sh ship`, and the clock's `RECORDS` list names `life/personal/me/todo.md`. Nanna's memory lock moved from the record (`hodd/memory/rodd/.lock`) to the state shelf (`state/nanna-memory/rodd.lock`).

**Why:** plan 442 closes P-0096, P-0174, P-0167 and the lock half of P-0152.

**Tests:** `bin/records/tests/test_registry_writers.sh`, `bin/records/tests/test_todo_file.py` (the ship case), `bin/records/tests/test_nanna_memory.py` (the lock shelf case).

**Source:** plan 442; P-0096, P-0174, P-0167, P-0152.
