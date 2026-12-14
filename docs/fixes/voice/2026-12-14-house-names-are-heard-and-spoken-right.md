# House names are heard right and spoken right

**Fault.** Rödd heard "Bilskirnir" as "Skírnir", wrote Hœnir as "Honer" or "Honeer", and said the names as English.
The engine was given no vocabulary and no lexicon.

**Fix.** One list, `bin/voice/house-names.tsv`, plus a private one in the home. `bin/voice/house-engine.py` starts the
engine with it: the ear gets hotwords and puts mishearings back, Kokoro gets sounds. The Piper door and `ear.sh` read
the same list. The window's "starting" check now knows the launcher's command line. The voice answers to Vár.

**Proof.** `bin/voice/tests/test_house_names.sh` (hermetic) and `test_house_names_live.py` (Kokoro audio into the
engine's own ear handler, small model: every listed word heard). The Piper respellings were tried by hand, not by a
test: Hœnir and Huginn are still weak through Piper.

**Not proven.** A person's own voice in a live room: that needs the pin flipped and the voice restarted.
