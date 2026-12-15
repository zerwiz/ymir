## assistant · unversioned · 2026-12-15 — the Telegram voice reply strips Markdown before speaking

### Why
The outbound Telegram voice reply read Markdown punctuation aloud (`asterisks asterisks`).

### What changed
- `systems/skirnir/services/speech-text.py`: `strip_markdown` strips bold/italic markers, code
  fences and backticks, headings, table pipes and separator rows, list bullets, `[text](url)` links,
  images and HTML comments, then collapses whitespace.
- `systems/skirnir/services/mouth.sh` runs it before speaking, for every mouth path.
- Test `systems/skirnir/services/test_voice_markdown.py`, run by gate `skirnir-voice-markdown`.

### Proving it
`python3 systems/skirnir/services/test_voice_markdown.py`.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: Markdown is stripped before speech.
