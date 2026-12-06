# The voice window can start a stopped engine, from the pin

**Date:** 2026-12-05 (pin lookup added 2026-12-06) · **Component:** voice

## What was wrong

The idle watcher lowers the voice engine after five quiet minutes, and a start can die during warm-up. In both
cases the window showed only words such as "starting … and never answered". The window cannot run a shell, so the
operator had nothing to press.

A first version of the fix (below) raised the engine from the toolbox's own tree. A toolbox started under one
release kept raising the engine from that release after the pin flipped to a newer one: the old ear, the old turn
timing and the old head proxy came back. A release flip does not restart the window's toolbox, so the toolbox's own
path goes stale.

## What changed

- `voice-toolbox.py` has a new door, `POST /engine`. It runs the helm's own launch, `voice-door.sh host --now`,
  detached, and returns at once; the window polls `/desk` until `engine_up`.
- A raise younger than 240 s is not repeated. An older one is a start that hung, and a press may replace it.
- `_engine_root()` picks the tree to launch from at every press: `$YMIR_RUNTIME_DIR`, then the home's
  `config/runtime.env`, then `~/ymir-runtime`, and only then the toolbox's own tree. A candidate counts only if it
  carries `bin/voice/voice-door.sh`.
- The window's button ("Start the voice engine") lives in the Rödd repository.

## Proof

- `tests/test_voice_toolbox_engine_root.py`: the env pin wins; a `runtime.env` change is seen without a restart;
  `$HOME` is expanded; a pin without the door falls through to the toolbox's own tree.
- Live: engine stopped, button shown, pressed, engine answered and the button withdrew (14 s cold; 109 s when the
  online head's warm-up took 95 s).
