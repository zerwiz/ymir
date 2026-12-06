#!/usr/bin/env bash
# voice-engine-door
gate voice-engine-door "POST /engine refuses a non-loopback Origin (403) and an implicit press (400), and the raise is not duplicated, replaced when hung, and honest when it fails (judge items 4, 5 on PR 1014)" \
               python3 "$ROOT/tests/test_voice_toolbox_engine_door.py"
