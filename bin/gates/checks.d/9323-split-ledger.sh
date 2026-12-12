#!/usr/bin/env bash
# split-ledger — the proof a move lost nothing knows a split from another repository and an author map, and an app
# that lived outside apps/.
gate split-ledger "split-ledger verifies a split from another repository, through an author map, and outside apps/" \
     bash -c 'python3 "$1/bin/apps/tests/test_split_ledger_source.py" && python3 "$1/bin/apps/tests/test_split_ledger_paths.py"' _ "$ROOT"
