#!/usr/bin/env bash
# voice-idle-out
voice_idle_out_check() {
  bash "$ROOT/bin/voice/tests/test_voice_idle.sh" &&
  bash "$ROOT/bin/voice/tests/test_kokoro_idle_stop.sh"
}
gate voice-idle-out "the voice engine lets the card go after a quiet window, and never cuts a call" voice_idle_out_check
