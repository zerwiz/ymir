## core · unversioned · 2026-12-11 — `ymir registry`: where is it, who runs it, is it up

### Why

Plan 312, and its note of 2026-12-10: the house records its machines, errands, clones, plans, doors and teams in as many
places, on several machines. Each lookup was done by hand, took minutes, and several answers were wrong.

### What changed

- `ymir/registry.py`: one index, one row shape (`kind, id, where, who, up, detail`), generated from the existing records.
  Features carry their catalogue entry IDs.
- `ymir/seat_facts.py`: what one seat says about itself. Stdlib only and fed over ssh, so a seat answers before it is
  updated.
- `ymir/registry_api.py`: the read-only API on loopback, port 8323 (`YMIR_REGISTRY_PORT`).
- `bin/ward/door_ward.py`: 8323 is a warded door, so the heart publishes it behind the seat token like the others.
- `config/units.yaml` and `bin/fleet/fleet-ensure.sh`: the heart raises `registry-write.timer` (every 5 minutes) and
  `ymir-registry.service`.
- `ymir/proc.py`: `run` can feed a child's stdin.

A switched-off service reads `off`, never `down` (plan 404). A seat that did not answer makes its rows `unknown`.

### Proof

`uv run --frozen pytest -q`: 97 passed. `bash bin/fleet/tests/test_fleet_ensure_record_doors.sh` and
`python3 bin/ward/tests/test_door_ward.py` pass. Run on a live fleet from two machines, one of them the heart on
Python 3.12: four seats answered both times. The output is in the pull request.
