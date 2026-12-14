#!/usr/bin/env bash
# voice-hearback — a spoken yes runs what was asked, and Rödd hears the arm holder's fresh answer.
gate voice-hearback "a spoken yes runs what was asked, and Rödd hears the arm holder's fresh answer" \
               bash "$ROOT/bin/voice/tests/test_voice_confirm_hearback.sh"
