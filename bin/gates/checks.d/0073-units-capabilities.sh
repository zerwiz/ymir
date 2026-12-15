#!/usr/bin/env bash
# units-capabilities — a machine capability gates a unit; no hardware, no unit (plan 444, P-0146).
gate units-capabilities "a machine capability gates a unit and a seat without the hardware skips it" \
     bash "$ROOT/bin/engine/tests/test_units_capabilities.sh"
