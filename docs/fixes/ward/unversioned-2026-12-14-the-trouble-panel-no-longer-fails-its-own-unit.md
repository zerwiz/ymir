# The trouble panel no longer fails its own unit on a red reading

**Date:** 2026-12-14 · **Component:** ward (`bin/ward/trouble.py`, `bin/ward/trouble.sh`, `config/units.yaml`,
`bin/ward/tests/test_trouble.sh`)

## What was wrong

`trouble-panel.service` runs `trouble.sh check --notify`, which exits 1 when any signal is red. systemd marked the
unit `failed`. The house-units contract counts failed units, so the panel then read its own unit as more trouble.
The unit was failed on every machine measured.

## What changed

`check --as-unit` exits 0 once the reading is taken and kept, red or not. The unit passes it. A call by hand keeps
exit 1 on red. A crash of the reader still fails the unit.

## Proof

`bash bin/ward/tests/test_trouble.sh` passes, with one new case: `check --as-unit` exits 0 on a planted red.
