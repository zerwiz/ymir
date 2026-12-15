#!/usr/bin/env bash
# vexa-services — the model door and the calendar mirror beside a local Vexa.
gate vexa-services "the Vexa model door needs its token; the calendar mirror leaves auto-join off and never deletes a held meeting" \
     python3 "$ROOT/systems/snotra/tests/test_vexa_services.py"
gate vexa-services-install "the Vexa install reads Vexa's ports, refuses what is missing and a local-model Vexa, and gates its tailnet door" \
     bash "$ROOT/systems/snotra/tests/test_vexa_services_install.sh"
