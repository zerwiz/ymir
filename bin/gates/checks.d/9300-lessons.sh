#!/usr/bin/env bash
# lessons — the judge's recurring items (model literal, new port, appended history, stale register) are caught
# before the push by bin/gates/guards/lessons-guard.sh (2026-12-10).
gate lessons "the judge's recurring items are caught before the push" \
     bash "$ROOT/bin/gates/tests/test_lessons_guard.sh"
