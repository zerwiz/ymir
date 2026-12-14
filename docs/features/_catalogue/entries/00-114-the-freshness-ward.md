---
section: core-install-run-operate
---
| Ward | **The freshness ward** (`bin/ward/freshness.sh`) | Every repeating duty in the home's `hodd/config/duties.yaml` declares its door, interval, stamp and mend (`safe`, `ask` or `never`). `check` prints one row per duty (fresh, STALE, NEVER, UNKNOWN or SKIP) with its age and interval, and exits 1 when a duty is STALE or NEVER. `--derive` prints the register from the cron rows and user timers that exist today. `cron --apply` gives every safe duty a Nornir row. The trouble panel carries it as the `duties` row | [The freshness ward](docs/features/the-freshness-ward.md) |

## CHANGE LOG

- 2026-12-14 — added with the ward (plan 426).
