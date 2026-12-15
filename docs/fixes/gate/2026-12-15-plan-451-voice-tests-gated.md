## gate · unversioned · 2026-12-15 — plan 451's kokoro idle-stop test is gated

### Why
Plan 451 added `bin/voice/tests/test_kokoro_idle_stop.sh`; `test_every_test_runs` found it unlisted.

### What changed
`bin/gates/checks.d/0430-voice-idle-out.sh` now runs `test_kokoro_idle_stop.sh` beside `test_voice_idle.sh`.

### Proving it
`bash bin/gates/tests/test_every_test_runs.sh` — 0 unlisted.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: plan 451 test gated.
