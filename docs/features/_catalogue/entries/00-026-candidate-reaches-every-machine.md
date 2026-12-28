---
section: core-install-run-operate
---
| Core | **A new candidate reaches every machine by itself** (`bin/engine/candidate-follow.sh`) | Cutting a RULES/59 candidate (`bin/forge/gather.sh --candidate`) marks every machine in the fleet over its own road. Each machine's 5-minute loop builds and flips a release, runs Eir, the contracts and the apps' checks, and sends its row back; a failing head is tried three times and left alone, a call on the desk defers the move, a machine silent for an hour pages with the one command, and finished branches that waited two hours are folded into the next candidate. The merge clears every marker | [A new candidate reaches every machine](docs/features/candidate-reaches-every-machine.md) |
