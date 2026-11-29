---
section: agents-work-collaboration
---
| Assistant | **The never-say guard** (`systems/skirnir/services/outbound_guard.py`; not yet wired into any send path) | One check before a message leaves: secrets and addresses are withheld by code, the operator's own list adds names and patterns, a hit cites its entry and is redacted or held, entries that need judgement are reported as unjudged, and an unreadable list holds everything | [The never-say guard](docs/features/the-never-say-guard.md) |

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
