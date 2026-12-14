# The gate opens its own road to the card seat

**Date:** 2026-12-13 · **Component:** voice

**What was wrong.** CI refused the gate's first shape twice: `voice-gate.py`, `voice-card.py` and `piper-serve.py` did
not answer `--help`, and `ymir-voice-forward.service` restarted without a start limit. A limit on that unit would have
left the road dead after five tries while the card seat slept.

**What changed.** The unit is gone. The gate opens the ssh forward itself when a window asks (`YMIR_VOICE_CARD_HOST`),
so it also switches back at once. The gate's own unit carries `StartLimitIntervalSec` and `StartLimitBurst`, and the
three scripts answer `--help`.

**Proved.** `bin/voice/tests/test_voice_gate.py` with a stand-in ssh: the road is opened, and opened again after it
drops. `bin/gates/help-line.py --check` and `bin/gates/tests/test_unit_start_limit.sh` pass.
