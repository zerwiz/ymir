---
section: agents-work-collaboration
---
| Delivery | **Batched delivery, twice a day** (`bin/forge/batch-delivery.sh` · [how-to](docs/features/batched-delivery.md)) | A script, with no agent in the loop, gathers each configured repository's finished branches into one batch, runs its gate and build once, installs every app side by side on every named machine and checks it, and opens one pull request per repository only when every trial passed. A priority-1 lane does the same for marked fixes and never opens a pull request. An agent is told only of a conflict or a failed check. It never merges (the merge door does, after the reviewer's approval) and it enables no timer. Proved by `.agents/tests/batch-delivery.test.sh`, with stand-ins for the machines and apps | [docs/features/batched-delivery.md](docs/features/batched-delivery.md) |

## CHANGE LOG

- 2026-12-15 — added with the door.
