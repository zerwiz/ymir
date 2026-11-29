#!/usr/bin/env bash
# business-desk — the business bot's walls hold, and business mail never reaches the arm when it is routed.
gate business-desk "the business desk keeps its walls, its one operator and its mail route" \
     python3 "$ROOT/bin/business/tests/test_desk.py"
