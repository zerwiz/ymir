## fleet · unversioned · 2026-12-14 — a sleeping seat reads asleep, not red

### Why

A handheld and a phone sleep most of the time. Every measurement read them as broken: `fleet roads: RED`, and the
timed job exited 3, which the scheduler raised as a HIGH alarm.

### What changed

- A registry row may say `"intermittent": true`. When such a seat does not answer, its road is `asleep`
  (`bin/fleet/roads_record.py`, `bin/fleet/fleet-status.sh`, `bin/fleet/fleet-registry.sh`), with when it was last
  seen. It is not red, so the timed job exits 0 and tells nobody.
- The fleet registry row carries `road.last_seen`, and the hall's Fleet view draws `asleep` muted with its why, never
  with the ok mark (`apps/hlidskjalf/src/components/FleetViews.tsx`).
- The record keeps `last_seen` per seat across measurements.
- `bin/fleet/road-lib.sh` gains `road_intermittent [name]`, for checks that ask about one seat.
- A seat without the mark that loses its road is red as before.

### Test

`bash bin/fleet/tests/test_roads_job.sh`, `bash bin/fleet/tests/test_fleet_registry.sh`, and
`bun test tests/fleet-views-cloth.test.ts` in `apps/hlidskjalf`
