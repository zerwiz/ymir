# The watcher says why before it takes the engine off the card

**Date:** 2026-12-13 · **Component:** voice

**What was wrong.** Proved live on the card seat: the rail asked for its biggest preset, the watcher killed the engine
and the preset loaded in 19 s. But no `yield:` line reached `idle.log`: the watcher's unit is bound to the engine's, so
systemd ended it the moment the engine died, before it wrote.

**What changed.** `voice-idle.sh` writes the reason first, then stops the engine.

**Proved.** `bin/voice/tests/test_voice_card.sh` checks the line exists at the moment of the kill.
