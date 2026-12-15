#!/usr/bin/env bash
# skirnir-smoke-verdicts — a passing check is never booked as a failure, and the Ymir pitch explains.
#
# Under `--quiet` (the nightly row) every passing check of Skírnir's smoke test also counted as a failure.
gate skirnir-smoke-verdicts "one verdict per smoke check, quiet or not, and a squatted voice port is named" \
     bash "$ROOT/systems/skirnir/tests/test_smoke_verdicts.sh"
gate skirnir-pitch "the Ymir pitch is built from public facts and an archived record never answers" \
     python3 -W ignore -m unittest discover -s "$ROOT/systems/skirnir/services" -p 'test_pitch.py'
gate skirnir-no-speech "a seat with no speech skips the voice checks, and a speech seat with no shipped idle-stop skips the idle-stop check" \
     bash "$ROOT/systems/skirnir/tests/test_smoke_no_speech_seat.sh"
gate skirnir-voice-markdown "the Telegram voice reply strips Markdown before it speaks" \
     python3 -W ignore -m unittest discover -s "$ROOT/systems/skirnir/services" -p 'test_voice_markdown.py' 
