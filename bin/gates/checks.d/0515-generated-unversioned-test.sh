#!/usr/bin/env bash
# generated-unversioned-test — the guard for generated registers is proved: unstaged, untracking allowed, check refuses.
gate generated-unversioned-test "the generated-register guard refuses stray staging and tracked generated files (plan 443)" \
     bash "$ROOT/bin/gates/tests/test_generated_unversioned.sh"
