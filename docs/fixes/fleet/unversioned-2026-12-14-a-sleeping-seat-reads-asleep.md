## fleet · unversioned · 2026-12-14 — a sleeping seat reads asleep, not red

### Why

A handheld and a phone sleep most of the time. Every measurement read them as broken: `fleet roads: RED`, and the
timed job exited 3, which the scheduler raised as a HIGH alarm.

### What changed

- A registry row may say `"intermittent": true`. When such a seat does not answer, its road is `asleep`
  (`bin/fleet/roads_record.py`, `bin/fleet/fleet-status.sh`, `bin/fleet/fleet-registry.sh`), with when it was last
  seen. It is not red, so the timed job exits 0 and tells nobody.
- The record keeps `last_seen` per seat across measurements.
- `bin/fleet/road-lib.sh` gains `road_intermittent [name]`, for checks that ask about one seat.
- A seat without the mark that loses its road is red as before.

### Test

`bash bin/fleet/tests/test_roads_job.sh`
