# The symlinked shelf keeps its policy (hodd -> private-hodd)

**What was wrong.** After `safe_path` resolves a path through the home's `hodd -> private-hodd` symlink to the
tracked `private-hodd/...` path (PR #1302), the policy checks still compared against `hodd/...`: a plaintext
`private-hodd/secrets/...` path was not refused, append-only logs under `private-hodd/memory/...` lost their union
rule, and retired roots were not matched. `home-sync.sh ship` on the heart also still named `hodd/...` to git.

**What changed.** `ymir/homedoor/common.py` gains `_logical()` and judges secret paths, append logs, logs, retired
paths and hold reasons by the logical `hodd/` name; `client.py`'s daily-log check does the same. `bin/vault/
home-sync.sh ship` canonicalises a named `hodd/...` path to `private-hodd/...` before its checks and `git add`.

**Proof.** `tests/core/test_homedoor.py` — a path named through the symlinked shelf keeps its policy, and a real
door write through `hodd/notes.md` lands at `private-hodd/notes.md`; door suite 36 passed.
