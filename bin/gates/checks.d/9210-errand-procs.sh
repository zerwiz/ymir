#!/usr/bin/env bash
# errand-procs — a closed seat stops what its worker left running in the worktree, and nothing else (2026-12-03).
gate errand-procs "a closed seat stops its worker's leftovers and never an older or outside process" \
     bash "$ROOT/bin/seat/tests/test_errand_procs.sh"
