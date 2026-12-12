# Every seat holds a record for every online seat

**Symptom:** `bin/fleet/machine-record.sh show` listed only the seat it ran on, or old copies left by a hand-run
`registry-check.sh derive`.

**Cause:** `fleet-ensure` and the fleet tick wrote this machine's record only. `state/` is not shared through the
home, so a record never left the machine that wrote it. A home whose `config/cron.yaml` predates the tick has no tick
either, and nothing said so.

**Fix:** `ymir fleet collect` (`ymir/fleet.py`) asks every seat with a road for its record, using the measurer and
ssh road of `bin/fleet/registry_derive.py`, and keeps the answers in this machine's state. `fleet-ensure ensure` and
the 15-minute tick call it. `ensure` prints `NOT ARMED` when the home has no tick row.

**Test:** `bin/fleet/tests/test_fleet_collect.py` (throwaway home, fake ssh).
