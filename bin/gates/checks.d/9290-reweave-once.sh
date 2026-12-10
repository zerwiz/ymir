#!/usr/bin/env bash
# reweave-once — a merge that conflicts only on woven registers completes at once, and they are woven ONCE,
# from the merged tree, after it (bin/records/reweave-owed.sh, 2026-12-10).
gate reweave-once "woven registers are rewoven once, from the merged tree, after a merge" \
     bash "$ROOT/bin/gates/tests/test_reweave_once_after_merge.sh"
