# Gróa ends with a named reason

**Date:** 2026-12-12 · **Component:** engine · **Found by:** plan 350-a (build queue 1.8), the night audit of 2026-12-12

## What broke

The nightly log said `GUARD: groa-update.sh exited N (sha → sha)` and no more.

- The leash ran `git fetch --all && groa-update.sh`. One remote that did not answer stopped the night before Gróa ran,
  and git's exit 128 was reported as Gróa's.
- A dirty or skipped home was one row in a table, and the closing line still said `whole`.
- Exit 4 printed its reason several lines above the end.
- `style_title` was called before its library was loaded: `command not found` on every run.

## The fix

- `groa-update.sh` prints `groa-update: held — not renewed: <target>: <why>` for a home or pin left where it stood (a
  dirty one names its first three paths), and on any exit but 0 a last line `groa-update: exit N — <why>`.
- The leash no longer ends on a failed pre-fetch. Its `GUARD:` line and fault report carry the reason; a held target is
  logged as `Gróa held: …` and written to the daily log.
- The Nornir update job and Eir's night line carry the same reason.

A held tree still exits 0: a clean skip is a pass, and it is now named.

## The test

`tests/core/test_groa_reason.py`: five of its six cases fail on the tree before this change.

## CHANGE LOG

- 2026-12-12 — written with the fix.
