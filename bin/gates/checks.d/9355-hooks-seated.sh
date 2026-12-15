#!/usr/bin/env bash
# card:
#   id: hooks-seated-gate
#   does: hooks are seated at seat time and commit-msg strips attribution
#   when: gate run
#   run: bin/gates/tests/test_hooks_seated.sh
#   effect: read
# end card
# hooks-seated — hooks are checked/seated at seat time and commit-msg strips AI attribution (plan 441, P-0144/P-0037/P-0181).
gate hooks-seated "a seat refuses a checkout with unseated gates and strips AI attribution" \
     bash "$ROOT/bin/gates/tests/test_hooks_seated.sh"
