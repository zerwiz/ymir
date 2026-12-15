## gates · unversioned · 2026-12-14 — the usage census, and a new script must name its caller

### Why
Things were built and never put on a road that uses them, and nothing measured it (plan 416).

### What changed
`bin/ward/usage-census.sh` lists uncalled `bin/` scripts and failed Ymir units, keeps a verdict per row, and files one
wake for new rows. `new-door-guard.sh` refuses a push that adds a `bin/` script nothing names. First run: 18 uncalled
scripts.

### Files
- `bin/ward/usage-census.sh`, `bin/ward/usage-census.py`, `bin/ward/tests/test_usage_census.sh`
- `bin/gates/guards/new-door-guard.sh`, `bin/gates/guards.sh`, `bin/gates/checks.d/9340-usage-census.sh`
- `docs/features/usage-census.md`

## CHANGE LOG

- 2026-12-14 — Eindri plans-410-425: written for plan 416 §4 and §5.1.
