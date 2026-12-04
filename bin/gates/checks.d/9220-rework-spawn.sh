#!/usr/bin/env bash
# rework-spawn — the fix step writes a brief the spawn road accepts and stops after three workers per pull request (2026-12-04).
gate rework-spawn "a judge's rework seats a local worker the spawn accepts, bounded per pull request, never from a non-git folder" \
     bash "$ROOT/bin/forge/tests/test_rework_spawn.sh"
