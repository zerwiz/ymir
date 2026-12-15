# A model's tool-call markup was spoken and written on a live call; and the gate closed a window that took its seat back

**Problem 1.** On a Bilskirnir call Nanna said, and wrote, `</DSML invoke> </DSML calls>`: DeepSeek's own tool-call
markup, handed back as plain content, went straight to the speech engine and the transcript.

**Fix 1.** `bin/voice/control_markup.py` takes that markup out (a whole call block, arguments with it; a tag split
across pieces is held until it can be judged; a plain `<` or `>` is left alone). `bin/voice/head-proxy.py`, which sits
between the engine and the model, runs every streamed and every whole answer through it, so it is never spoken. Bilskirnir
keeps the same rules for what it shows (its own fix note). The calls inside such a block are dropped, not run.
Test: `bin/voice/tests/test_head_proxy_markup.py` (the exact string, every cut of it, through the real proxy).

**Problem 2.** After the gate gave a quiet window's seat back, the window taking it again straight away met the
engine's "All 1 session slots are in use" (the engine frees the seat a moment later), and the gate closed the window:
a live call dropped (measured 2026-12-15 on a 3-minute call, twice).

**Fix 2.** `voice-gate.py` `_try_patiently`: a refusal that says the slot is still held is tried again for up to 8 s
(`YMIR_VOICE_SLOT_PATIENCE_SECONDS`) before it counts; any other refusal counts at once. Test: the "slot patience"
claims in `bin/voice/tests/test_voice_gate.py` (28 ok).
