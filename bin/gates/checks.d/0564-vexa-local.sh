#!/usr/bin/env bash
# vexa-local — the local Vexa wiring: owner and models checked, values validated, images labelled (plan 427).
gate vexa-local "a local Vexa is wired only with a named owner and listed models, and its images are labelled" \
     bash "$ROOT/systems/snotra/tests/test_vexa_local.sh"
