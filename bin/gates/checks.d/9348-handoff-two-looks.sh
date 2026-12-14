#!/usr/bin/env bash
# handoff-two-looks — one idle look never files a worker as finished (P-0034).
gate handoff-two-looks "a worker is judged silent only after reading idle twice, minutes apart" \
     bash "$ROOT/bin/agents/tests/test_handoff_two_looks.sh"
