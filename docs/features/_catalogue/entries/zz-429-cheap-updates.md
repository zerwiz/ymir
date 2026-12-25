---
section: core-install-run-operate
---
| Ward | **Cheap updates** (`bin/forge/candidate-table.py` · `bin/model/cheap-step.py` · `bin/ward/cheap-measures.py` · `apps.sh update --ref`) | A change lands on few tokens: an app installs its candidate with `--ref`, the one PR carries a per-machine table that blocks until every machine is green, one judge sits at a time, and small reading steps run on the fleet's own local model, never with a secret. The measures are read from the ledgers | [Cheap updates](docs/features/cheap-updates.md) |

## CHANGE LOG

- 2026-12-25 — added with plan 429.
