# 2026-12-14 — the house measures its disk and containers (plan 337)

The night audit of 2026-12-12 found plan 337 unbuilt: `housewatch.sh` had no disk or container row, and Eir had no
`containers` surface. A full disk and stray containers could still crash the house with no warning.

- `bin/ward/house_probe.py` measures df, btrfs allocation and the containers. It never reads a container's
  environment.
- Garmr's rules judge each kind; the hound polls every five minutes and says each finding once.
- `housewatch.sh` gains the rows `disk` and `containers`.
- Eir gains the surface `containers`; its mend is `bin/ward/house-mend.py mend` (owned containers only, once an hour,
  never during a call), and what it cannot mend goes to the hound.
- The schedule example gains the mend (every 15 minutes) and the nightly reap of marked, exited containers.

The container law for project repositories already ships in the collaboration kit (RULES/23 and 24,
`scripts/containers.sh`), so plan 337's `RULES/21` is not added a second time.

Test: `bin/ward/tests/test_house_probe.sh` (gate `house-probe`), against a fake docker and fixture disk numbers.

## CHANGE LOG

- 2026-12-14 — written with the change.
