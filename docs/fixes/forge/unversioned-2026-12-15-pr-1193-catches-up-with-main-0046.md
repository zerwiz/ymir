## forge · unversioned · 2026-12-15 — PR 1193 catches up with main

PR 1193 was CONFLICTING after main moved. The heart merged `origin/main` into it. Only woven indexes collided; they were
re-derived once in the merging tree, and only the ones both sides touched are kept (bin/fleet/INDEX.md bin/forge/INDEX.md ).

Test (after the merge): rework-spawn 74/0.
