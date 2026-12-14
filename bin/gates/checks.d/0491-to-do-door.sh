#!/usr/bin/env bash
# to-do-door — his to-do is written and read through one door, from the shell and from Nanna's tools.
gate to-do-door "the to-do door lists, adds, ticks and removes in his file, and Nanna's tools go through it" \
     python3 "$ROOT/bin/records/tests/test_todo_file.py"
