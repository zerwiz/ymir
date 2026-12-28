# The lore rule: change logs, and `--check` covers `.hermes.md` and `SOUL.md`

**Date:** 2026-12-28 · **Component:** seat (`bin/seat/seat-surface.sh`, `tests/test_lore_answer_all_seats.sh`) · **Errand:** `rework-1326-0dafe81`

Follow-up to `docs/fixes/seat/2026-12-28-every-seat-answers-what-is-ymir-from-the-lore.md` (same change, judge rework).

## What was wrong

1. The 2026-12-28 edits to `.agents/assets/agents/contract/lore-and-naming.md` and
   `docs/contract-history/README.md` had no `## CHANGE LOG` entries (RULES/06).
2. `bin/seat/seat-surface.sh --check` verified the lore rule in the seat file and the Claude core
   import, but did not verify the Hermes `.hermes.md` or the rendered `SOUL.md`. The template
   wording also did not carry `$LORE_KEY` verbatim.

## What changed

| file | change |
|---|---|
| `.agents/assets/agents/contract/lore-and-naming.md` | a `## CHANGE LOG` entry for the 2026-12-28 rule |
| `docs/contract-history/README.md` | a `## CHANGE LOG` entry for the 2026-12-28 row |
| `bin/seat/assets/hermes-soul.md.in` | the sentence now uses `$LORE_KEY` verbatim |
| `bin/seat/seat-surface.sh` | `--check` refuses a `.hermes.md` or a rendered `SOUL.md` that lost `$LORE_KEY` |
| `tests/test_lore_answer_all_seats.sh` | renders the Hermes surfaces in a sandbox and proves the pass and both refusals |

Source: the judge's rework items on PR #1326.
