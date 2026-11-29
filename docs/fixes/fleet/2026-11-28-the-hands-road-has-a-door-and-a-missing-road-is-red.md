# The hand's road has a door, and a missing road is red

**Date:** 2026-11-28 · **Component:** fleet · **Found by:** the operator asking the phone to send a letter

## What broke

The roaming seat (the `hand`) had no road to the fleet: no userspace daemon, no sign-in, and nothing to raise either.
`fleet-status.sh` said so only as one cell in a table. Two further faults sat in that table:

- every road needed a TUN device: `ssh` to a tailnet name cannot connect through userspace networking;
- the host list was read with a tab separator, and `read` collapses consecutive tabs, so a seat with **no ssh user**
  had its tailnet name read as the user and its tailnet name read as empty.

## The fix

- `bin/fleet/road-lib.sh` is the one owner of how this machine reaches another: in userspace mode ssh goes through
  `tailscale nc`. `fleet-status.sh`, `roads.sh` (including the generated ssh block) and `road-up.sh` ask it.
- `bin/fleet/road-up.sh --role hand` raises, checks and lowers the userspace road, one line per fact.
- `fleet-status.sh` names the road (`local` · `tailnet` · `tailnet-userspace` · `none` with `why`, replacing `down`
  and `no road`), records the measurement, and raises an alarm for a declared seat with no road. The session digest
  shows that alarm with its age. `--last` reads the record.
- Fields are separated by `\x1f`.

## The test

`bin/fleet/tests/test_hand_road.sh` runs the doors against invented seats with a stand-in tailscale and ssh.
Not yet proven on a phone.

## CHANGE LOG

- 2026-11-28 — written with the fix.
