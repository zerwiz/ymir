#!/usr/bin/env bash
# voice-word — only the voice seat can make a line the operator's word.
gate voice-word "a proven Rödd line is the operator's word, a claim of hers is not" \
               bash "$ROOT/bin/voice/tests/test_voice_word.sh"
