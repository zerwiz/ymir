# A path through a home symlink resolves to the path git tracks

**What was wrong.** The 2026-12-17 home reorg renamed `hodd/` to `private-hodd/` and left
`hodd -> private-hodd` as a compatibility symlink. The heart's home door writes through the link
and then asks git to add the spelled path (`hodd/...`): git refuses
`pathspec 'hodd/memory/comms/home-canary.jsonl' is beyond a symbolic link`. Every seat's write
under `hodd/` queued behind it (100+ from whynot since 15 Dec) and no home write landed.

**What changed.** `safe_path` in `ymir/homedoor/common.py` resolves the path under the home and
returns the real in-home relative path (`private-hodd/...`) when a link inside the home is
crossed. The door therefore writes and adds the file where git tracks it. A link that leads out
of the home is still refused (403).

**Proof.** `tests/core/test_homedoor.py::test_safe_path_follows_a_home_symlink_to_the_path_git_tracks`
— 34 passed (`python3 -m pytest -q tests/core/test_homedoor.py`).
