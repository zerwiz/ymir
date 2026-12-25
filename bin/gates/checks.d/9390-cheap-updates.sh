#!/usr/bin/env bash
# cheap-updates — plan 429: one judge at a time, the cheap step stays on the fleet and never carries a secret, a
# candidate's table needs every machine, an app installs a candidate by --ref, the measures read the ledgers.
gate cheap-step "the cheap step is local only, refuses a secret, never approves, and counts without keeping the text" \
     python3 "$ROOT/bin/model/tests/test_cheap_step.py"
gate cheap-measures "the measures of plan 429 are counted from the state's own ledgers, never guessed" \
     python3 "$ROOT/bin/ward/tests/test_cheap_measures.py"
gate candidate-table "a candidate is proven only when every machine answered at its head and every cell passes" \
     python3 "$ROOT/bin/forge/tests/test_candidate_table.py"
gate apps-candidate-ref "an app installs a candidate with --ref, stays on it until it merges, and a ref is only ever a name" \
     python3 "$ROOT/bin/apps/tests/test_apps.py"
