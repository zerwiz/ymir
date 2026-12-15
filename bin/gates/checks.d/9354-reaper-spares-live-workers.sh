#!/usr/bin/env bash
# reaper-spares-live-workers — the reaper never closes a worker that has not finished (P-0034).
gate reaper-spares-live-workers "the reaper closes a finished worker and never a live one" \
     bash "$ROOT/bin/seat/tests/test_reaper_spares_live_workers.sh"
