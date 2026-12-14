## seat · unversioned · 2026-12-14 — the seat-lock stand-in gives the lock to a session, and waits cheaply

`bin/seat/lock-hold.sh` holds the session lock while no session does. A real session was refused it: the lock read the
stand-in as another live primary, so `rodd-arm.sh hold` and `saga-wake-drain.sh ack` refused until a hand restarted the
unit. While waiting, the stand-in also started the engine several times every 20 seconds.

### What changed

- `lock.py`: a live harness session takes the lock over from the stand-in (only while no arm child is alive behind
  it). A bare shell does not, the stand-in never takes it from a session, and no session takes it from another.
- `rodd-arm.sh hold` and the drain's `ack` use the same rule.
- `lock-hold.sh` waits on the owner with the shell alone and asks the engine again only when the owner or the lock
  file moves, or every fifteenth pass.

Test: `bin/seat/tests/test_lock_standin.sh` (the takeover cases fail on the code before; the waiting case fails on the
old loop run at the test's interval: 13 then 25 engine calls).
