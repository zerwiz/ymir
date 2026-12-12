#!/usr/bin/env bash
# check-rollup — the seal judges the newest check row per name, which is the row GitHub shows.
#
# 2026-12-12, #1101 and #1098: a mend that only rewrote the pull request's body re-ran the gate on
# the SAME sha, so `statusCheckRollup` carried `whole-tree` twice — one success and one older
# failure. The seal road walked every row and refused both heads as red, and no body mend could
# ever remove the old row. The newest row is the verdict; this gate keeps it that way.
gate check-rollup "the seal judges the newest check row per name, on both of its roads" \
     bash "$ROOT/bin/forge/tests/test_check_rollup.sh"
