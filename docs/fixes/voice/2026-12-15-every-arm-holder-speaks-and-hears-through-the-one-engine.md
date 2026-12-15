# Every arm holder speaks and hears through the one voice engine

**Date:** 2026-12-15 · **Component:** voice · **Found by:** plan 451 part 6 (the Allfather: each arm holder must speak to him and hear him through heimdall's GPU engine; no second engine)

## What was missing

Only Rödd used the engine. The heart, whynot, nidavellir and heimdall could write to his room but not say a line in a voice, and no seat could turn a recording into words through the card.

## The fix

- The voice gate answers `GET /gate/say?text=&voice=` with a WAV from the first seat that can speak: the card seat's gate, then this machine's own Kokoro (raised on demand), so the order is heimdall's card, whynot, the heart. It touches the session lease so the idle watcher never lowers the mouth mid-sentence.
- `bin/voice/say.sh "<words>" [--room]` and `bin/voice/hear.sh <audio>` (`arm_voice.py`) are the doors any seat calls. Each seat has one stable Kokoro voice that is never Rödd's. `hear` streams the recording over the gate's realtime socket and prints the ear's words.
- The toolbox keeps the arm holder he talks to (`GET/POST /talk`, in the home, same for every window) and speaks a line in that seat's voice (`GET /talk/say`). Rödd's menu has the choice (part of the rodd change).

Not done here: the window does not yet auto-play an arm holder's own voice; its answer reaches him through Nanna reading the room, and `/talk/say` is the door for playing it.

## Test

`bin/voice/tests/test_arm_voice.py` (11 checks: say, card first, fall back, refuse, lease, hear, the doors) and `bin/voice/tests/test_voice_sessions.py` (the talk-to checks). `test_voice_gate.py` still 32/0.
