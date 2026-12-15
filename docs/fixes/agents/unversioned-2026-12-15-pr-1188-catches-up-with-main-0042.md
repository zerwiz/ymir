## agents · unversioned · 2026-12-15 — PR 1188 catches up with main

PR 1188 was CONFLICTING after main moved. The heart merged `origin/main` into it. Only woven indexes collided; they were
re-derived once in the merging tree, and only the ones both sides touched are kept (bin/agents/INDEX.md bin/fleet/INDEX.md bin/forge/INDEX.md ).

Test (after the merge): drain classes 39/0, veil 33/0, landing 48/0, land warnings 18/0.
