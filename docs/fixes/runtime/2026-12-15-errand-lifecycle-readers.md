## runtime · 2026-12-15 — supervisor, desk and Eir read the lifecycle record

### Why

A pane closed by hand was read as a vanished seat and re-seated (P-0155); a finished worker was reported as a lost
hand by the desk (P-0082); and an idle marker could outlive its closed errand (P-0035). All three inferred state
from a pane or a status file instead of the one lifecycle record (plan 438).

- `src/ymir_runtime/reseat.py` treats `closed`, `closed-by-hand` and `vanished-by-hand` as terminal, never re-seats a
  seat whose `seat_state` is done, and when herdr's pane list no longer holds the recorded pane records
  `closed-by-hand` instead of re-seating.
- `src/ymir_runtime/watch.py` does not judge a gone pane when the errand's lifecycle record is closed.
- `src/ymir_runtime/lifecycle.py` is the one reader of the record.
- `bin/seat/desk-inventory.sh` treats a `reported`/`closed` record as a finished hand.
- `bin/seat/seat-reap.sh` treats the record as terminal when deciding a seat can be closed.
- `bin/agents/eir-doctor.sh` ignores an idle marker whose errand's record is closed.
- `src/ymir_runtime/seat.py` records `seated` through the control door.

### Files

- `src/ymir_runtime/lifecycle.py`
- `src/ymir_runtime/reseat.py`
- `src/ymir_runtime/watch.py`
- `src/ymir_runtime/seat.py`
- `bin/seat/desk-inventory.sh`
- `bin/seat/seat-reap.sh`
- `bin/agents/eir-doctor.sh`
- `src/ymir_runtime/tests/test_reseat.py`
- `bin/seat/tests/test_desk_finished_hand.sh`

### Test

`PYTHONPATH=src python3 -m unittest ymir_runtime.tests.test_reseat` and `bash bin/seat/tests/test_desk_finished_hand.sh`.
