## skirnir · unversioned · 2026-12-14 — a seat with no speech skips the voice checks

### Why
The smoke failed on a machine that serves no speech: no kokoro unit, no idle-stop, nothing answering (P-0117). The
voice checks are now a clean skip there. A seat that has the unit or the idle-stop and cannot speak still fails.

### Files
- `systems/skirnir/services/smoke.sh`
- `systems/skirnir/tests/test_smoke_no_speech_seat.sh`
