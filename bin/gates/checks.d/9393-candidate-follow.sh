#!/usr/bin/env bash
# candidate-follow — plan 434 step 7: a candidate reaches every machine by itself.
# The cutter enrols the fleet, each machine's five-minute loop builds and flips (or
# updates an app with --ref), sends its row back, a silent or failed page is retried,
# finished branches fold into the next round only once their ref is fetched, and a
# failed checks row is never reported as Proven.
gate candidate-follow "a candidate reaches every machine by itself: enrolment, each machine's loop, rows back, silent pages and the fold" \
     bash "$ROOT/bin/engine/tests/test_candidate_follow.sh"
