# A missing ear model no longer kills the engine

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.** Three kinds of seat did not speak:

1. A server seat had its engine disabled with no gate in front of it, so nothing woke it.
2. Two other seats raised the engine and it died at start: the ear model their settings named (`small`, the
   default) was never downloaded, and the engine starts with `HF_HUB_OFFLINE=1`. The gate reported only that
   nothing answered on the port.
3. A gate that tried a card seat without a gate of its own gave the reason `None`, and `voice-door.sh status`
   said `answers now: no` for an engine the gate would wake.

**What changed.** `bin/voice/voice-door.sh`: before it raises the engine it checks that the ear model is on the
machine and fetches it once if not, and says which model when the fetch fails; `status` says the gate wakes a
sleeping engine. `bin/voice/voice-gate.py`: a card seat with no gate is named as that. The seats were set up with
the gate of plan 423 (machine settings, not in this repository).

**Proved.** `bin/voice/tests/test_voice_door_ear_model.sh`. Live, one text turn through the gate on three seats
returned spoken audio.
