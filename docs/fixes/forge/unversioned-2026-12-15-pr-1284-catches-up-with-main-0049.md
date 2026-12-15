## forge · unversioned · 2026-12-15 — PR 1284 catches up with main

PR 1284 was CONFLICTING after main moved. The heart merged `origin/main` into it. Only woven indexes collided; they were
re-derived once in the merging tree, and only the ones both sides touched are kept (bin/forge/INDEX.md ).

Test (after the merge): judge placement 33/0.
