#!/usr/bin/env bash
# nanna-memory.sh — Nanna's own memory, read and corrected by hand.
#
#   nanna-memory.sh list|add|search|correct|forget|seed   (nanna-memory.sh --help for the options)
#
# The store is under the home's hodd/memory/rodd/; the logic is nanna_memory.py beside this file.
# Exit: 0 done · 1 refused or failed · 2 usage.

# card:
#   id: nanna-memory
#   name: Nanna
#   does: keep and search the voice's own memory, and correct or forget a line of it by hand
#   when: what Nanna remembers; correct the voice's memory; the voice's own lessons and preferences
#   run: bin/records/nanna-memory.sh search "<words>"
#   effect: read, write
#   test: bin/records/tests/test_nanna_memory.py
#   mcp: remember_own, recall_own
#   reason: the well is the house's shared memory; this one is the voice's own, small and hand-correctable
# end card
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/nanna_memory.py" "$@"
