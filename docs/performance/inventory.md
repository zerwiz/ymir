# Performance: the inventory (`bin/gates/inventory.sh`)

Not a service: a generator that the weave, the install, the update and the session start run once per worktree they
touch. The box watch saw it as `python3 - <tree> write` at about 320 MB and a full core, often two at once on the heart.

Measured 2026-12-12 on this seat, on the tree at `23be44155` (1,705 tracked `bin/` files, 1,689 doors).

| | Before | After |
|---|---|---|
| write | 73 s of one core, 340 MB | 9 s, 124 MB |
| `--check` | 72 s, 332 MB | 10 s, 129 MB |
| file reads | 2.8 million | one per file |

Budget (CI, `bin/gates/tests/test_inventory_lean.sh`): `--check` within 45 s and 200 MB on the whole tree.

## CHANGE LOG

- **2026-12-12** — measured and written by the lean-house round (plan 409 §5).
