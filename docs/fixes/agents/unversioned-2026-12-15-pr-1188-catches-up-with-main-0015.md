## agents · unversioned · 2026-12-15 — PR 1188 catches up with main again

PR 1188 was approved at `dd9e11526`, then turned CONFLICTING as main moved. The heart merged `origin/main` into it.
Only woven indexes collided; the code files (`veil.py`, `veil.sh`, `landing_owed.py`, `saga-wake-drain.sh`) merged
cleanly. The indexes were re-derived once in the merging tree, and only the six the merge touched are kept.

Test (after the merge): `test_veil.sh` 33/0, `test_landing_owed.sh` 48/0, `test_saga_land_warnings.sh` 18/0,
`saga-wake-drain-classes.test.sh` 39/0.
