# A Rödd line is the operator's word, and a claim of hers is not

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.** A line spoken through Rödd reached the arm holder as "Rödd (the voice) to the arm holder" and was
treated as one more agent. `rodd-arm.sh tell` also signed every unnamed sender as Rödd, so any script could be her.

**What changed.**

- The voice seat signs each line (`bin/voice/voice_word.py`). `rodd-arm.sh tell --proof` and `eindri-send.sh` accept
  her name only with that proof.
- The wake drain verifies the proof on reading and stamps the line `[from the Allfather, by voice through Rödd]`.
- A sender with no `--from` is now what it really is. A claim of the voice with no proof is renamed an agent's.
- A turn that drained a proven line answers into Rödd's room, and other agents heard in it get a receipt.
- The contract's core and the seat render name Rödd and Nanna as his voice.

**Proved.** `bin/voice/tests/test_voice_word.sh`.
