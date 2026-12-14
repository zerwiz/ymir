# The freshness ward names a duty that stopped running

**Date:** 2026-12-14 · **Component:** ward · **Found by:** plan 426 (the freshness ward), from the audit of 2026-12-13

## What broke

The house measured state and never freshness. Every recurring fault in the audit was a timed duty that had quietly
stopped, and no surface said so:

- Eir's mend had no timer at all.
- One machine's behaviour contracts had not run for nine days, and nothing scheduled them anywhere.
- The registry kept a machine `dark` until something probed it again.
- The Veil receipt queue only grew, because no duty drained it.

Each duty had a door and something that could serve as a stamp. Nothing read the stamps against an interval.

## The fix

- **The register.** The home's `hodd/config/duties.yaml` lists each repeating duty with its door, interval, stamp and
  mend (`safe`, `ask` or `never`). It is seeded from `--derive` (every Nornir row and every installed user timer) and
  from the stamps that already exist. An interval nobody declared is `unknown` and reads UNKNOWN. The ward never
  guesses one.
- **The ward.** `bin/ward/freshness.sh` is a shell shim over `bin/ward/freshness.py`. `check` prints one row per duty
  (`fresh`, `STALE`, `NEVER`, `UNKNOWN`, `SKIP`) with its age and interval, and exits 1 when a duty is STALE or
  NEVER. A `unit:*.timer` stamp reads SKIP only when the timer is not installed here. A timer that is installed but
  switched off is judged by its last trigger against the interval, so it reads STALE or NEVER, and its line names
  `systemctl --user enable --now <timer>`. `--derive` prints the register as the doors stand today. A declared mend is kept, a new door is `ask`, and a
  door whose script is gone drops out.
- **The clock.** `cron --apply` writes a Nornir row for each `safe` duty into one marked block of the home's
  `config/cron.yaml`. A row that is already on the schedule is kept. The contracts run, which had no row, now has one.
- **The trouble row.** `bin/ward/trouble.py` has a `duties` signal. It names the stale duties with their age, interval
  and door. A home with no register is SKIP.

## The test

`bin/ward/tests/test_freshness.sh` runs on a planted home with a faked clock, and all 37 checks pass. It covers these
cases:

- A stamp past its interval reads STALE, and the check exits 1.
- No stamp reads NEVER.
- A stamp inside its interval is quiet, and the check exits 0.
- An unknown interval reads UNKNOWN, and another role's duty is SKIP.
- A timer's last trigger and an ISO time under `{host}` are read.
- A timer that is installed but switched off reads STALE (it last fired a day ago, its interval is 5m, and the check
  exits 1) or NEVER (it never fired). A timer that is not installed stays SKIP. Against head 62d7947 all three read
  SKIP and the check exits 0, so these checks fail there.
- `cron --apply` writes one block, keeps a scheduled row, and stays idempotent.
- When a safe duty's row is removed, it is named at once and reads STALE within one interval.
- The derive keeps, adds and drops duties as described above.
- The trouble row is red, green, or SKIP with no register.

Against the old tree, 31 of the checks fail. The gate is `bin/gates/checks.d/0563-freshness-ward.sh`. The existing
tests `test_trouble.sh` and `test_trouble_veil.sh` still pass.

## CHANGE LOG

- 2026-12-14 — written with the fix (plan 426 §3, errand plan426-freshness).
- 2026-12-14 — the feature page is catalogued in docs/features/_catalogue/ (the features guard).
- 2026-12-14 — errand rework-1184-62d7947, for the judge's item on PR #1184: an installed timer that is switched off
  is judged as STALE or NEVER, never SKIP. SKIP is kept for a unit that is not installed here. Added the test.
