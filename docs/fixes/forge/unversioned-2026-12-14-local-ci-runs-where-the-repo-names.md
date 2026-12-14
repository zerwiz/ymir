## forge · unversioned · 2026-12-14 — local-ci can prove a repository on a machine other than the heart

### Why
Some private repositories are too heavy to build on the heart, and `local-ci` ran only there (plan 418).

### What changed
A repo entry may name `host:`. The unit may be seated on a forge or dev machine, where a scheduled pass judges only
the repos that name it. Entries without `host` stay the heart's.

### Files
- `bin/forge/local-ci.sh`, `bin/forge/tests/test_local_ci.sh`
- `.agents/config/units.yaml`, `.agents/config/local-ci.yaml.example`
- `docs/features/local-ci.md`

## CHANGE LOG

- 2026-12-14 — Eindri plans-410-425: written for plan 418 §5.2.
