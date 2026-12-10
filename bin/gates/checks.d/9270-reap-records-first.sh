#!/usr/bin/env bash
# reap-records-first — `reap.sh --apply` never deletes a local-only branch before its record row is written.
#
# After `git gc --prune` that row is all that is left of the branch (plan 403 §3.4). The test proves both ways:
# the real door passes, and a copy of it with the record step cut out is refused.
gate reap-records-first "no local-only branch is deleted without its record row written first" \
     bash "$ROOT/tests/test_reap_record.sh"
