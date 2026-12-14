#!/usr/bin/env bash
# vexa-services — the model door and the calendar mirror beside a local Vexa.
gate vexa-services "the Vexa model door needs its token; the calendar mirror leaves auto-join off and never deletes a held meeting" \
     python3 "$ROOT/systems/snotra/tests/test_vexa_services.py"
