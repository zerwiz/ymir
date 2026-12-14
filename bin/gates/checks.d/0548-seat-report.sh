#!/usr/bin/env bash
# seat-report — plan 334 A: one read-only seat report that never reads an unmeasured thing as 0.
gate seat-report "the seat report is valid JSON, says unknown for what it cannot measure, and carries no address" \
     bash "$ROOT/bin/fleet/tests/test_seat_report.sh"
