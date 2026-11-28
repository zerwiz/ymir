#!/usr/bin/env bash
# grein-home — a Grein's home is laid out whole, its private half stays in the user's home.
#
# PLAN 383 (the layout only) — the seed is dry by default, overwrites nothing, and names a private
# folder that would land in the Grein's own repository.
gate grein-home "a Grein home keeps its private half in the user's home and a seed overwrites nothing" \
     python3 -B "$ROOT/bin/vault/tests/test_grein_home.py"
