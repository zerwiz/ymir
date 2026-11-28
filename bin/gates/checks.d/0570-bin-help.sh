#!/usr/bin/env bash
# bin-help — every entry script under bin/ answers --help before it runs anything.
gate bin-help   "every bin script answers --help"             python3 "$ROOT/bin/gates/help-line.py" --check
