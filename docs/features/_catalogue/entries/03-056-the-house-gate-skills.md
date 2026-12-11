---
section: surfaces-what-you-look-at
---
| Portal | **The House gate — Skills** (Hlidskjalf `#/house/skills` · `GET /api/house/skills`) | Every skill on every shelf (ships, local, home, box, pi) from the one index `bin/agents/skill-index.sh` writes: read a skill and its files, edit it, write a new one on the home shelf, install a pack by the vendor road, retire a home skill through the shelf's `.retired` list (the files stay; Restore brings it back), move a machine skill aside. A shipped skill is read-only (it changes by PR); every home change is shipped through `bin/vault/home-sync.sh`. `GET /api/house` lists every room and its routes for Bilskirnir and Landviði | [Guide](docs/features/the-house-skills.md) |

## CHANGE LOG

- 2026-12-11 — Bilskirnir track C (plan 259 §15.9, item 1): the House gate and its Skills room.
