# The voice engine installs and runs on an older card

**Date:** 2026-12-14 · **Component:** voice

**What was wrong.** Installing the engine on a seat with a Pascal card (compute capability 6.1) did not give a
working engine:

1. The default torch wheel has no kernels for the card: `no kernel image is available for execution on the device`.
2. The door set the ear to `float16` on any card; this card has no float16 in CTranslate2.
3. The engine starts offline, but the install fetched no models. The mouth's G2P model downloads with pip, which a
   uv venv does not have.
4. `--install` failed on a second run because the venv already existed.
5. A head named in the environment did not reach the head proxy: `no online base url`.
6. `YMIR_VOICE_GPU=off` did not pin the mouth to the CPU on a seat without a desk.

**What changed.** `bin/voice/voice-door.sh`: the compute type is probed, an old card gets the CUDA 12.6 torch build,
the install fetches the models and reuses its venv, the proxy receives an allow-list of `RODD_HEAD_` names (never a key or token),
and `off` pins the CPU.

**Proved.** `bin/voice/tests/test_voice_door_old_card.sh`. Live on the old card: three turns at 2.7 to 5.0 s end to
end on the card, 6.0 to 15.6 s on the CPU. The install was not re-run from an empty venv after the change.
