---
section: agents-work-collaboration
---
| Delivery | **Local CI** (`bin/forge/local-ci.sh` · the `local-ci` timer, heart only) | Every 10 minutes the heart runs each private repo's own check commands on every open PR head, inside a heavy lane, and posts the free `local-ci` commit status: `success`, or `failure` naming the first failing command (a timeout is a failure). Each head is judged once; `check --force` judges it again. Only a private repo is judged, and a fork head is never run, because the head's code runs on the host. The seal reads it like any check. Repos and commands live in the home's `config/local-ci.yaml` | [Local CI](docs/features/local-ci.md) |

## CHANGE LOG

- 2026-12-12 — added with the tool (hosted CI off on the private repositories).
- 2026-12-12 — a judge's rework of pull request 1127: the row says a non-private repo and a fork head are refused.
