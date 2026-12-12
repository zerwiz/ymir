# Fix: the door ward guards the plane's API and tells the door which seat called

**Date:** 2026-12-12 · **Component:** ward · **Plan:** 259 §15.12, 194 (PR #1031), 392

## What was missing

The plane (zerwiz/ymir-plane) runs on the heart on loopback (`127.0.0.1:3897`). A seat's runner must reach it over the
tailnet with the record doors' bearer token, never a public road and never a tunnel (plan 259 §15.12). The ward knew
only the record doors, the a2a directory and the registry; and the door behind it learned nothing of who called, so
the plane could not give a seat only its own work.

## What changed

- `bin/ward/door_ward.py`: the plane's API is a warded door (`YMIR_PLANE_PORT`, default 3897, ward on 23897), so
  `fleet-ensure.sh doors` publishes it the same way as the others (`tailscale serve`, tailnet only, after it refuses a
  tokenless call).
- After a token checks out, the ward forwards `X-Ymir-Seat: <seat>` (the seat whose token it was). A caller's own
  header of that name is dropped: only the ward may say it. The token itself is still never handed to the door.

## Proof

- `python3 bin/ward/tests/test_door_ward.py`: 19 tests, OK. New: the door receives `X-Ymir-Seat` with the token's seat
  even when the caller sends its own; the plane's port is one of the warded doors (`3897 23897`).

## On the heart

Takes effect when the heart's `door-ward` unit restarts on the new commit, and `bin/fleet/fleet-ensure.sh doors`
publishes the new ward port. The plane trusts the header only when its own `PLANE_TRUST_DOOR_WARD=1` is set
(zerwiz/ymir-plane).
