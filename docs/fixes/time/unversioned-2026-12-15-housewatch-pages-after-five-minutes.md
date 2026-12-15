## time · unversioned · 2026-12-15 — a service pages after five minutes down

### Why
A service restart of a few seconds woke the helm (plan 430). housewatch now pages a service only after five
minutes down, runs the quiet-fault checks, and posts the alarm digest once a day from 07:30.

### Files
- `bin/time/housewatch.sh`
