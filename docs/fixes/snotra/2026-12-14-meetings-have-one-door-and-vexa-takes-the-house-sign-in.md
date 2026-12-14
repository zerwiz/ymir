# Meetings have one door, and Vexa takes the house sign-in

**What was wrong.** A local Vexa offered only Google, Microsoft or a test address at sign-in, and
nothing in Ymir could list, start or stop a meeting for another page to use.

**What changed.** `vexa-local.sh render --sign-in` adds the operator's own OpenID Connect issuer to
Vexa's web page, through a small carried patch. `meetings.sh` is the one door to meetings: list, show,
send, stop, sync. It keeps Snotra's record as the only store.
When the engine runs on another machine, the door runs itself there over the fleet's SSH road.

**Proof.** `systems/snotra/tests/test_meetings_door.py` and `test_vexa_local.sh`.

When the engine runs on another machine, the door runs itself there over the fleet's SSH road.
