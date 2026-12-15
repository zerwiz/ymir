#!/usr/bin/env bash
# todo-ships — the to-do door ships its write through the home door.
gate todo-ships "the to-do door writes through home-sync ship and the clock's RECORDS names the to-do file" \
     bash -c "python3 \"$ROOT/bin/records/tests/test_todo_file.py\" >/dev/null && grep -q 'life/personal/me/todo' \"$ROOT/bin/vault/home-sync-clock.sh\""
