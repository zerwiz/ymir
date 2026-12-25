# Wake gate review follow-ups — help, gate membership, load wording and count

The judge's PR #1315 review found four faults:

1. `bin/notify/wake_gate.py` now answers `-h`/`--help` before reading state, so the
   help-line gate is clean (953 judged, 0 lacking).
2. `bin/notify/tests/test_wake_gate.sh` is now run by the `notify-collapse` gate in
   `bin/gates/checks.d/9369-notify-collapse.sh`, so every-test-runs is clean.
3. `docs/features/alarm-tiers.md`, plan 430 P-0185 and the `load_sender` docstring now
   say the load line names the sending machine, how many cores of work were sent and
   the busiest program; a seat cannot be recovered from `SSH_CONNECTION` alone.
4. `test_wake_gate.sh` gained the `--help` check and a pass/fail summary: 11 passed,
   0 failed.

Source: judge review of PR #1315 at head dfb61aaf8d60, 2026-12-25.

## Correction (2026-12-25)

The earlier claim that a seat cannot be recovered was wrong: `load_sender` now names the
seat from `YMIR_SEAT` on the ssh session or the machine's primary seat in the home's
`seats.yaml`, and the tests prove it. The plan change log attribution is corrected there
to the judge's review follow-up.
