#!/usr/bin/env bash
# clients-door — the clients register door lists and shows from the home it is given.
gate clients-door "clients.sh list and show read the register, and refuse an unknown id" \
     bash "$ROOT/bin/gates/tests/test_clients_door.sh"
