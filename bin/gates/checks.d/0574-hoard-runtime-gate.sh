#!/usr/bin/env bash
# hoard-runtime-gate — Eir's hoard row refuses runtime locks and the retired identity-save shelf in the record.
gate hoard-runtime-gate "Eir's hoard row refuses a lock or retired saves shelf in the record and its mend archives them to state/" \
     bash "$ROOT/bin/agents/tests/test_hoard_runtime_gate.sh"
