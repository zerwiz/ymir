#!/usr/bin/env bash
# silence-survives — a notify silence is never lost to another writer (P-0069).
gate silence-survives "silences set at once are all still there" \
     bash "$ROOT/bin/notify/tests/test_silence_survives.sh"
