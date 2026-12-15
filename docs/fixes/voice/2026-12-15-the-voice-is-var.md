# The voice is Vár, not Nanna (P-0211)

**What was wrong.** The Allfather renamed Rödd's voice Vár ("Nanna should have changed name", 2026-12-15), but Nanna
was still shown: the room lines the arm and the helm write, the transcript labels and session titles the voice tools
produce, the seat render's sentence about his voice, the contract (AGENTS.md item 3), the naming table, the skill docs,
the voice glossary that taught the engine her old name. P-0203's live fix on the heart's engine made it worse by
setting the prompt "You are Nanna" (the repo's `voice-door.sh` already said Vár through `YMIR_VOICE_NAME`).

**What changed.** Every shown Nanna is Vár. Old room lines marked Nanna are still read as hers (`legacy-id` lines in
`rodd_wake.py` and `voice_tools.py`). The glossary row for Nanna is gone, so the ear and mouth no longer teach it.
Identifiers stay: `nanna_memory.py`, `nanna-memory.sh`, `NANNA-MEMORY.md`, and the memory `source` tag. The contract's
prior text is kept in `docs/contract-history/AGENTS-2026-12-15.md`. The apps are changed in their own repos
(Rödd `eindri/sindri-two-small-asks-from-jose-f5bd244e`, Bilskirnir the same branch name).

**Test.** `bin/voice/tests/test_no_nanna.sh` fails if the voice side, the seat render, the contract or the naming table
shows Nanna; the apps carry the same test (`tests/no-nanna.sh` in each).

**Follow-up.** The test's own header once quoted the old name, which the test then found in the generated `bin/voice/INDEX.md`; the header no longer quotes it.
