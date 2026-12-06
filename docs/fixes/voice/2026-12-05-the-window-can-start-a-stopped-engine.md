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

## Correction (2026-12-06)

`POST /engine` above answered **any** POST, and the launch it hands down is `voice-door.sh host
--now` — the one flag that steps past the desk guard. A page that could reach the toolbox's loopback
port could therefore raise a GPU process with the guard bypassed. The door now asks two questions
first: a **non-loopback `Origin` is refused 403**, and a bare POST is refused 400 because the press
must say `{"action": "start"}`. Nothing is spawned on either refusal. Proved by
`tests/test_voice_toolbox_engine_door.py` (gate row `voice-engine-door`) over a real socket, and by
the four states of `_engine_start()` — answering, younger than 240 s, hung past 240 s, spawn failure.
Note for the window: the button must send `{"action": "start"}`, and an older face that sends nothing
now reads the 400's own detail. Judge item 4 on pull request 1014.
