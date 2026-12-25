# Herdr naming follow-ups — state probe, bare errand ids and the unnamed arm

The plan 460 merge left three review items in the shipped code.

1. `bin/agents/eindri-watch.sh` appended `print(...)` to the comment line inside the
   inline Python state probe, so the probe raised `IndentationError` and every arm
   reported `state=unknown`. The comment now stands alone and the print is the loop
   body; `bin/agents/tests/test_eindri_watch_stale.sh` proves the state is parsed.
2. `bin/agents/tell.sh` resolved `eindri:<id>` by exact name only, while `who.sh`
   accepted a bare errand id. `herdr_pane_for` now strips `arm:`, `eindri:`,
   `review:` and `nornir:` before comparing; `test_tell_doors.sh` proves
   `tell.sh --dry-run my-errand` finds `eindri:my-errand`.
3. `bin/seat/arm-seat.sh` invented `arm:<host>` for an unnamed seat. It now keeps
   `arm:unnamed`, as RULES/44 requires, and `docs/features/herdr-pane-names.md`
   says so.

Source: judge review of PR #1311 (head b8880baea63e), 2026-12-25.
