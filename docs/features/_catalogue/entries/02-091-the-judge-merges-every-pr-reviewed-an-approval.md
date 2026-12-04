---
section: agents-work-collaboration
---
| Review | The judge merges — every PR reviewed, an approval merged at once | `review-watch.sh --keeper` seats the judge for every open PR head (or hands it to a developer seat); `judge-merge.sh` carries out the verdict — a NEEDS-REWORK seats a local worker on the pull request's own branch (`rework-spawn.sh`, at most three per pull request across heads, `YMIR_AUTO_REWORK=off` switches it off); `pr-seal.sh seal <n> --repo --head` re-checks the gates and merges under the owner's account | [docs/features/the-judge-merges.md](docs/features/the-judge-merges.md) |

## CHANGE LOG

- 2026-12-04 — the row names the fix step: a NEEDS-REWORK seats a local worker, bounded to three per pull request across heads, switched off with `YMIR_AUTO_REWORK=off`.
- 2026-11-20 — review-mend: added missing heading for #863
