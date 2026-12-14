---
section: core-install-run-operate
---
| Ward | **The house watches its disk and containers** (`bin/ward/house_probe.py` · `bin/ward/house-mend.py`) | Free disk, btrfs allocation and every container are measured, judged by the guardian and shown by the house watch. A broken container with an owner is restarted once an hour; exited containers marked reapable are removed nightly; images and volumes are never touched. Lines are set in the home's `config/guardian.yaml` | [The house watches its disk and containers](docs/features/the-house-watches-disk-and-containers.md) |

## CHANGE LOG

- 2026-12-14 — added with the probe (plan 337).
