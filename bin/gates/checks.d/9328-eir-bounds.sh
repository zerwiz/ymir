#!/usr/bin/env bash
# eir-bounds — Eir's checks and mends stay bounded: claude hooks alone, no mend for an unregistered unit, one wait per off machine.
gate eir-bounds "the claudehooks, runtimepin and nornir rows of Eir are bounded and say the truth" \
     bash "$ROOT/bin/agents/tests/test_eir_bounds.sh"
