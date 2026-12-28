#!/usr/bin/env bash
# lore-answer-all-seats — the Allfather's word: when any user asks what Ymir is,
# every seat answers from docs/lore.md; the render check proves every seat carries it.
gate lore-answer-all-seats "every seat answers what Ymir is from docs/lore.md, and the render check refuses a missing rule" \
     bash "$ROOT/tests/test_lore_answer_all_seats.sh"
