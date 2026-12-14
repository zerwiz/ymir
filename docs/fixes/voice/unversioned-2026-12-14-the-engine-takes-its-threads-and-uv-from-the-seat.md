# The voice engine takes its threads and its uv from the seat

**Date:** 2026-12-14 · **Component:** voice · **Found by:** plan 400 Part G item 2 (the voice host on the server)

## What broke

On the server PyTorch spoke from one core, so the seat replaced the engine binary with a wrapper script that added
`--torch_num_threads 4`. The install used whatever `uv` came first on `PATH`, which there belongs to another tool.
The three Rödd user units were in no unit register.

## The fix

`YMIR_VOICE_TORCH_THREADS` in the machine's `voice.env` passes the count to the engine. `YMIR_VOICE_UV` names the
installer. `config/units.yaml` lists `rodd-voice`, `rodd-ui` and `rodd-toolbox` as adopted units on the heart.

On a seat that used the wrapper: set `YMIR_VOICE_TORCH_THREADS=4` and drop `YMIR_VOICE_BIN`.

## Test

`bin/voice/tests/test_voice_door_old_card.sh` (18 checks).
