#!/usr/bin/env bash
# lock-standin — the seat-lock placeholder never keeps a real session out (P-0103, P-0029).
gate lock-standin "a session takes the lock from the stand-in, which waits without starting the engine" \
     bash "$ROOT/bin/seat/tests/test_lock_standin.sh"
