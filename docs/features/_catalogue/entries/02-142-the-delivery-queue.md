---
section: agents-work-collaboration
---
| Delivery | **The delivery queue** (`bin/forge/delivery-queue.sh prs` · `branches` · [how-to](docs/features/the-delivery-queue.md)) | Plan 391. One read of every open pull request across the operator's own and kept repositories, each with its state from GitHub's own fields (green, red, conflicting, pending, held, draft) and what it waits on. A green PR names its merger. A second read lists every pushed branch with no open PR and recommends one action: delete, delete or reopen, gather, or ask. Read-only | [docs/features/the-delivery-queue.md](docs/features/the-delivery-queue.md) |
