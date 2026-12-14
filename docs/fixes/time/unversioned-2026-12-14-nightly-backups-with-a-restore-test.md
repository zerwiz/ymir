## time · unversioned · 2026-12-14 — nightly backups of the heart, with a restore test

### Why
Most of what is not on GitHub lived on one disk (plan 413).

### What changed
`bin/time/heart-backup.py` takes hard-linked nightly snapshots over ssh, copies databases with SQLite's backup,
prunes to 14 nights and 8 weeks, says a missed night and checks a restore. It does nothing until the home's settings
enable it.

### Files
- `bin/time/heart-backup.py`, `bin/time/tests/test_heart_backup.sh`
- `bin/gates/checks.d/9341-heart-backup.sh`
- `docs/features/heart-backup.md`

## CHANGE LOG

- 2026-12-14 — Eindri plans-410-425: written for plan 413.
