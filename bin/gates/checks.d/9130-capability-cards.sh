#!/usr/bin/env bash
# capability-cards — one card registry, read by every door (plan 385).
gate capability-cards "capability cards are well formed and every door reads the one registry" \
     bash "$ROOT/bin/gates/tests/test_capability_cards.sh"
