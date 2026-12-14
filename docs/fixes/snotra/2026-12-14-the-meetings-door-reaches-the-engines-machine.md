# The meetings door reaches the engine's machine

**What was wrong.** The meeting engine listens only on its own machine, so a web page served elsewhere could not use it.

**What changed.** With `VEXA_MACHINE` set, `systems/snotra/services/vexa/meetings.sh` runs itself on that machine over the fleet's SSH road. The engine stays on its loopback.

**Proof.** `systems/snotra/tests/test_meetings_door.py`.
