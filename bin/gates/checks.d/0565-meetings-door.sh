#!/usr/bin/env bash
# meetings-door — the one door to meetings, on a throwaway home against a stand-in engine (plan 427).
gate meetings-door "a meeting goes from send to a kept transcript through one door" \
     python3 "$ROOT/systems/snotra/tests/test_meetings_door.py"
