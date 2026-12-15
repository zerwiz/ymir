## gates · unversioned · 2026-12-15 — PR 1210 catches up with main

PR 1210 was CONFLICTING after main moved. The heart merged `origin/main` into it. Only woven indexes collided; they were
re-derived once in the merging tree, and only the ones both sides touched are kept (none).

Test (after the merge): test_worker_main_checkout PASS (main already carries the guard through #1279; this PR now adds only the seat-safe test fix).
