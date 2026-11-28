#!/usr/bin/env bash
# stranded-work — the delivery keeper finds work that never reached a remote, and rescues commits.
#
# PLAN 391 — a commit on a detached head in a second clone was seen by nothing. The keeper looks in
# every clone the errand records name; its rescue only fetches locally: no push, no commit, no overwrite.
gate stranded-work "work on no remote is found in every errand clone, and a rescue never pushes or overwrites" \
     bash "$ROOT/bin/forge/tests/test_stranded.sh"
