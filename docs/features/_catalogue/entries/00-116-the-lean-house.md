---
section: core-install-run-operate
---
| Ward | **The lean house: the memory ledger** (`bin/ward/box_ledger.py`, inside the `box-watch` timer) | Every five minutes the box watch writes down who holds the memory: every house program, found by its command line in whatever cgroup started it, plus every unit and container. Each sample records memory, swap and CPU, appended to `<home>/state/ward/mem-ledger.jsonl` and compressed weekly. Four signals ring once: `leak` (it grew at every check over the window and never fell back), `budget` (over its declared `budget:`), `idle-burn` (CPU with nobody asking) and `swap-held` (more in swap than in memory). What you switched off is `off`, never red. `box-watch.py ledger` shows the trend | [The lean house](docs/features/the-lean-house.md) |

## CHANGE LOG

- 2026-12-11 — added with the ledger (plan 409 step 1).
