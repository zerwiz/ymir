## runtime · unversioned · 2026-12-15 — the live proof of the session-lease voice fix (25 min held, line re-opened by itself, card route from the heart)

### Files
- *(none named)*

### What was proved
See `docs/fixes/voice/2026-12-15-a-live-session-keeps-the-engine-up.md`. A window was held 25 min (14:08–14:34) on a dev
gate while the real kokoro idle timer ran the new script: the speech server stayed up in all 26 samples. The gate was
killed once and the line re-opened by itself after 21 s. A connect from the heart's gate then reached the card seat's
engine (`ymir.engine = card`) once the card seat ran a gate.
