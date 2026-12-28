# Every seat answers "what is Ymir?" from docs/lore.md

**Date:** 2026-12-28 · **Component:** seat (`AGENTS.md`, `bin/seat/seat-surface.sh`) · **Errand:** `lore-answer-all-seats`

## What was wrong

The Allfather, by voice: when a user asks what Ymir is, every seat should answer from `docs/lore.md`. No instruction said so, so a seat answered with a label or from memory.

## What changed

| file | change |
|---|---|
| `AGENTS.md` | *How you speak* gains the rule, naming the making of the world, Brokk (bellows), Eitri/Eindri (craft), Völundr, Yggdrasil and the seven gates. The core is what every harness loads through the seat render |
| `.agents/assets/agents/contract/lore-and-naming.md` | the same rule in its topic |
| `bin/seat/seat-surface.sh` | the Hermes `.hermes.md` carries it; `--check` refuses a seat file, the core a Claude seat imports, the Hermes `.hermes.md` or the rendered `SOUL.md` that lost it |
| `bin/seat/assets/hermes-soul.md.in` | Hermes `SOUL.md` carries the same sentence (`$LORE_KEY`) |
| `tests/test_lore_answer_all_seats.sh` | holds the lore wording, the carriers, and the check's pass and refusal |
| `docs/contract-history/AGENTS-2026-12-28.md` | prior core text, verbatim |

The wording was checked against `docs/lore.md` §I–IV: Brokk works the bellows, Eitri is our Eindri and works the craft, Völundr is the master of the smiths, and the seven gates are Bifrost, Hlidskjalf, Svartalfaheim, Brokk, Utgard, Yggdrasil, Ratatoskr.
