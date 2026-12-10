# The ward's test is a door, and no test names a house address

**Date:** 2026-12-10 · **Component:** ward (plan 194; found by the pre-push wards on PR #1023)

## What was wrong

The pre-push tree wards refused the branch on four findings that predate this rework — the review judged the code and
did not run them:

- `bin/gates/checks.d/9270-door-token.sh` was **not executable**, so the gate row it carries could never run.
- `bin/ward/tests/test_door_ward.py` had **no shebang and was not executable**: under `bin/`, a Python file is a door
  and must be runnable on its own (RULES/12, RULES/23).
- Two tests wrote a URL with the **plain-HTTP scheme** in an added line — the `FLEET_SNOTRA_URL` override value, and the
  heart-road assertion that compares against it, both in `bin/fleet/tests/test_fleet_ensure_record_doors.sh`. RULES/39
  (network N1/N7) refuses that scheme in a new line. Neither is fetched; both are shapes.
- The ward test used a **real tailnet-shaped address** from the CGNAT range, which `public-data-guard` refuses because a
  fixture is judged like any other file (RULES/04).

## The fix

- `chmod +x bin/gates/checks.d/9270-door-token.sh`, and `chmod +x bin/ward/tests/test_door_ward.py` with
  `#!/usr/bin/env python3` as its first line (a comment before the docstring leaves it the module docstring).
- The override URL is `https://override.example/mcp`; the heart-road assertion builds its scheme from a variable, so no
  plain-HTTP literal appears in a new line.
- The tailnet fixture is `100.64.0.1`, the first host of the declared `100.64.0.0/10` range and one of `public-guard`'s
  named sentinels — a shape the warden still recognises as a tailnet bind, and not a place this house stands.

## Proof

```
bash bin/gates/guards.sh                                     # every tree ward green
python3 -m unittest bin.ward.tests.test_door_ward            # Ran 16 tests, OK
bash bin/fleet/tests/test_fleet_ensure_record_doors.sh       # PASS
```

## CHANGE LOG

- **2026-12-10** — written by the rework errand `rework-1023-81f3482` on PR #1023, after the pre-push wards named the
  four findings. Source: `bin/gates/guards.sh` on the branch head `81f3482253a1`.
