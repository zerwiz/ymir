# The home door resolves a symlinked shelf to its tracked path

**What was wrong (2026-12-18).** The heart's home now carries `hodd -> private-hodd` (the rename from
2026-12-15) while git tracks everything under `private-hodd/`. A seat still naming `hodd/...` in a home door
write (`home-sync.sh ship`, the door client) was refused: `git add hodd/...` cannot match an excluded symlink
and the tracked path is `private-hodd/...`; 102 writes queued behind it.

**What changed.** `safe_path` in `ymir/homedoor/common.py` now canonicalises a path through an in-home symlink
and returns the repo-relative tracked path (`hodd/notes.md` → `private-hodd/notes.md`), refusing anything that
resolves outside the home. The policy helpers (`_logical`) keep judging the shelf by its logical `hodd/` name
(secret paths, append logs, retired paths, hold reasons). `bin/vault/home-sync.sh ship` canonicalises a
`hodd/...` named path the same way on the heart before its checks and `git add`.

**Proof.** `tests/core/test_homedoor.py` — `test_safe_path_resolves_a_symlinked_shelf_and_policy_sees_logical_hodd`
and `test_a_write_named_through_the_symlinked_hodd_shelf_lands_at_private_hodd`; the door suite is 35 passed. A
temp repo with `hodd -> private-hodd` shipped `hodd/notes.md` through `home-sync.sh ship` and landed at
`private-hodd/notes.md`.
