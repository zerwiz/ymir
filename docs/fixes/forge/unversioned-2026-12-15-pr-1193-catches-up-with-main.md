## forge · unversioned · 2026-12-15 — PR 1193 catches up with main

PR 1193's judge found head `16e717334540` sound; the branch then moved to `373f437ab` and turned CONFLICTING as main
moved. The heart merged `origin/main` into it. `bin/forge/rework-spawn.sh` merged cleanly; only woven indexes collided.
They were re-derived once in the merging tree, and only the six the merge touched are kept.

Test (after the merge): `bin/forge/tests/test_rework_spawn.sh` 74/0.
