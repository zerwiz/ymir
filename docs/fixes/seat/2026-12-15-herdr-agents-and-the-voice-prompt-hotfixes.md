## seat · unversioned · 2026-12-15 — the heart's herdr-agents and Vár prompt hotfixes live in the candidate

### Why
Forseti had to re-apply two live hotfixes on the heart after every flip because they were not in the
candidate: the herdr-agents `--panes` cwd/foreground_cwd match, and the voice prompt's Vár identity plus
the microphone-interruption note.

### What changed
- `bin/seat/herdr-agents.py`: `--panes` keeps both `cwd` and `foreground_cwd` and matches `--cwd` against
  either, printing the foreground path when present.
- `bin/voice/voice-door.sh`: `init_chat_prompt` now says "You are $VOICE_NAME, the voice of Rödd and
  $OPERATOR_NAME's voice" and explains that his microphone interrupting the answer is normal.

### Proving it
`python3 bin/seat/herdr-agents.py --help` and `bash bin/voice/tests/test_voice_beside_call.sh`.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: folded the two live heart hotfixes into the candidate.
