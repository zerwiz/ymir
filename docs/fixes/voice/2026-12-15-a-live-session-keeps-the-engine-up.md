# A live Rödd session keeps the engine up, and a lost line re-opens by itself

**Date:** 2026-12-15 · **Component:** voice

**What was wrong.** At 13:56:10 Rödd said *"The line to the voice engine lost at 13:56:10 and could not be
re-opened … Answering from the CPU, slower."* Four causes sat behind it, found in the logs of the heart, the card seat
and a second seat:

1. **The window the Allfather used was the heart's** (the phone app, through the heart's page and gate), not
   the card seat's. The heart's gate (`ymir-voice-gate`) had tried the card seat and logged *"the card seat
   does not answer"*, then seated the session on the heart's own CPU engine (13:54:48). That is the CPU line.
2. **The card seat's engine was down because the idle watchers lowered it under a live session.** `kokoro-serve` was
   stopped at 07:43, and again at 14:07:37 within 5 min of being raised. `ymir-voice-host` was stopped at 13:30:42.
   Both watchers judge "idle" from recent requests or the engine's pool, and the gate **lends its seat back after
   25 s of quiet**, so the pool reads "nobody here" while a window is still open.
3. **The card seat ran no gate.** With no engine up there was nothing on its voice port to wake, so the card seat could
   never be woken by a connect (the forwarded port gave *connection refused*, over and over, in the heart's log).
4. **The window gave up too soon.** `recover()` made three tries in five seconds, then said "could not be
   re-opened" for good. At 13:56:10 the window's socket to the gate closed (`gave the seat back (the window left)`),
   and every later connect had to land in that five-second window.

**What changed.**

- `voice-gate.py` keeps a **session lease**: while any window is connected it touches
  `$XDG_RUNTIME_DIR/ymir-voice-session.lease` every 10 s, and a gate in front of a card seat calls
  `GET /gate/keepalive` on it, so the card seat's own watchers see a live session. `/gate/health` now says how many
  windows are open. With no window the beat stops.
- `voice-idle.sh` (the engine's idle-out) treats a fresh session lease as a held call.
- `tools/systemd/kokoro-idle-stop.sh` (new in the repository; it only lived in `~/.local/bin` before) has a third
  guard beside the stamp and Skírnir's lease: a session lease under 90 s old keeps the speech server up.
- Rödd (`patch/why.js`, in its own repository): after the quick knocks, a lost line is re-opened **slowly and
  without giving up** for ten minutes (waits of 5, 10, 20, then 30 s), saying *"still trying to re-open it"* in the
  caption. A refused key or microphone still ends at once.

**Routing (item 4).** The card seat needs a gate so a connect can wake it: set
`YMIR_VOICE_ENGINE_PORT=8898` in the card seat's `~/.config/ymir/voice.env` and run `bin/voice/voice-door.sh gate
--install`. A second seat already runs a gate with a CPU engine (`which-host` names itself because its own `voice.env`
names it; nothing runs there until a window connects, by design); to prefer the card seat's card it needs
`YMIR_VOICE_CARD_PORT=18890` and `YMIR_VOICE_CARD_HOST=<the card seat>`. Those lines are per-machine, in each machine's own
`voice.env`, never in the repository.

**Limits.** The lease is a heartbeat, 90 s: a gate that dies leaves a live session for at most 90 s. The gate does
not itself wake a card seat for a keep-alive; it only keeps one that is up.

**Proved.** `bin/voice/tests/test_voice_gate.py` (session lease, keep-alive, windows counted),
`test_voice_idle.sh` (claims 7 and 8), `test_kokoro_idle_stop.sh`; in Rödd `smoke/why.test.mjs` (a line lost for 90 s
returns by itself; a start that never ends is bounded at ten minutes). Live on the card seat (2026-12-15 14:08–14:34): a window held 25 min on
a dev gate and a fake engine, speaking synthesised speech every 90 s, while the real `kokoro-idle-stop.timer` ran the new
script. `kokoro-serve` stayed active in all 26 samples, five times past its 5-minute idle window (the old script had
lowered it at 14:07:37). The gate was killed once at 10 min; the window's line re-opened by itself 21 s later with the
caption "lost at 14:18:37, re-opened at 14:18:58". Then the card seat got a gate (`ENGINE_PORT=8898`,
`voice-door.sh gate --install`) and a connect from the heart's gate was answered by the card engine (`ymir.engine = card`).
