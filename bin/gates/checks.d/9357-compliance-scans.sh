#!/usr/bin/env bash
# compliance-scans — the one-pass config and skill-index scans still find faults (plan 448).
gate compliance-scans "the one-pass config scan and skill-index scan find planted faults" \
     bash "$ROOT/bin/gates/tests/test_compliance_scans.sh"
