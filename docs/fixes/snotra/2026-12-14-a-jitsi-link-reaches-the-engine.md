# A Jitsi link reaches the engine

**What was wrong.** `snotra-bot.sh` read a `meet.jit.si` link as an unknown platform, and sent no link for Jitsi, so the engine refused the bot.

**What changed.** The public Jitsi hosts are recognised, and Jitsi and Zoom joins carry the meeting link.

**Proof.** `systems/snotra/tests/test_meetings_door.py`. Not yet re-run against a live engine.
