# Load line names the sending seat, and the wake-gate failure count is fixed

The judge's second PR #1315 review found two remaining faults:

- `bin/ward/box-watch.py` `load_sender()` now names the seat that sent the work, taken
  from `YMIR_SEAT`/`YMIR_SEAT_NAME` on the ssh session or the machine's primary seat in
  `hodd/identity/seats.yaml`, alongside the machine, cores of work sent and busiest
  program. `test_box_watch.sh` proves both the roster seat and an exported seat name.
- `bin/notify/tests/test_wake_gate.sh` `bad()` no longer overwrites its incremented
  failure counter with `fail=1`; the summary now reports the real failed count.

Plan 430 P-0185 is restored to its original machine-and-seat requirement, with the
change-log attribution corrected. Source: judge review of PR #1315 at head
677e33823e25, 2026-12-25.
