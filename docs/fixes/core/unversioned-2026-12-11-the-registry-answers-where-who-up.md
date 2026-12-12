## core · unversioned · 2026-12-11 — `ymir registry`: where is it, who runs it, is it up

### Why

Plan 312, and its note of 2026-12-10: the house records its machines, errands, clones, plans, doors and teams in as many
places, on several machines. Each lookup was done by hand, took minutes, and several answers were wrong.

### What changed

- `ymir/registry.py`: one index, one row shape (`kind, id, where, who, up, detail`), generated from the existing records.
  Features carry their catalogue entry IDs.
- `ymir/seat_facts.py`: what one seat says about itself. Stdlib only and fed over ssh, so a seat answers before it is
  updated.
- `ymir/registry_api.py`: the read-only API on loopback, port 11752 (`YMIR_REGISTRY_PORT`), ward at 31752.
- `bin/ward/door_ward.py` and `bin/ward/security-audit.sh`: the registry is a warded door, so the heart publishes it
  behind the seat token like the others, and the audit judges it with them.
- `.agents/config/units.yaml` and `bin/fleet/fleet-ensure.sh`: the heart raises `registry-write.timer` (every 5 minutes) and
  `ymir-registry.service`.
- `ymir/proc.py`: `run` can feed a child's stdin.

A switched-off service reads `off`, never `down` (plan 404). A seat that did not answer makes its rows `unknown`.

### Why the registry's port is 11752

8323 is already the documented default of the calendar mesh door (`tools/calendar/reader.mjs`, `DEFAULT_PORT`), so the
registry took another number. It is 11752: five digits (RULES/07-C), free — nothing in the tree, in the home or on the
host claims 11752 or 31752 — and inside 10000–12767, because a warded door is published at port + 20000
offset (`bin/ward/door_ward.py`) and that ward must stay under the kernel's ephemeral range. Both code lines and the
doors test carry `allow-port:` saying so, as main's home door does.

### Proof

`uv run --frozen pytest -q`: 132 passed at the reworked head (97 at the first).
`bash bin/fleet/tests/test_fleet_ensure_record_doors.sh` passes, and `python3 bin/ward/tests/test_door_ward.py`
(16 tests) passes. Run on a live fleet from two machines, one of them the heart on
Python 3.12: four seats answered both times. The output is in the pull request.
