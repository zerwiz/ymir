# A timer that is installed but switched off reads STALE or NEVER, never SKIP

**Date:** 2026-12-14 · **Component:** ward · **Found by:** the judge, on PR #1184 at head 62d7947 (plan 426)

## What broke

`stamp_of()` in `bin/ward/freshness.py` returned `skip` for a `unit:*.timer` stamp whose timer was installed
(`LoadState=loaded`) but not active. `judge()` read that as SKIP, and `check` exited 0. A safe duty whose timer had
been switched off was never named. A 5-minute safe timer that last fired a day ago read SKIP. Every `unit:*.timer`
duty was open to it.

## The fix

- An installed timer that is not active is judged by its `LastTriggerUSec` against its interval, like an active one.
  A trigger older than the interval reads STALE, and no trigger reads NEVER. The note names
  `systemctl --user enable --now <timer>`, and the STALE line carries it.
- SKIP is kept only for a unit that is not installed on this machine.
- The SKIP and NEVER rows of `docs/features/the-freshness-ward.md` and the ward's first fix note say so.

## The test

`bin/ward/tests/test_freshness.sh` section 1b plants three timers: one switched off that last fired a day ago (5m
interval, safe), one switched off that never fired, and one not installed. They read STALE (and the check exits 1),
NEVER and SKIP. Against head 62d7947 all three read SKIP and the check exits 0, so three checks fail there. All 37
checks pass on the new head.

## CHANGE LOG

- 2026-12-14 — written with the fix (errand rework-1184-62d7947, the judge's item on PR #1184).
