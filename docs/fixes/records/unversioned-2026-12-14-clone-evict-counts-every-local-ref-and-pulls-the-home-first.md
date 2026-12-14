## records · unversioned · 2026-12-14 — clone eviction counts every local ref, and the registry is pulled before it is edited

### Why

The judge of pull request 1209 found three gaps in the clone-on-demand door:

1. `held()` counted only HEAD and local branches, so a clone whose only local-only ref was an annotated tag, a notes
   ref or a custom ref was reported clean and pushed, and `evict --apply` deleted it.
2. `set_clone()` edited `hodd/identity/projects.yaml` before any `bin/vault/home-sync.sh begin`, breaking RULES/50
   (begin with a pull).
3. `test_project_clone_evict.sh` did not prove the claimed `--sparse` clone or the no-remote eviction refusal.

### What changed

- `bin/records/project_clone.py` `held()` lists every local ref except remote-tracking refs and the stash, refuses any
  local commit no remote-tracking ref reaches, and refuses any tag, notes ref or custom ref missing from the remote
  (by `git ls-remote --refs`). A clone with no remote still refuses as `it has no remote`.
- `bin/records/project_clone.py` `set_clone()` now calls `begin()` (`home-sync.sh begin`) before reading and rewriting
  the registry, covering both `clone` and `evict --apply`.
- `bin/records/tests/test_project_clone_evict.sh` proves the sparse clone checks out only the named directory, an
  unpushed annotated tag, local-only notes and a custom ref refuse eviction, and a clone with no remote refuses it.

### Test

`bash bin/records/tests/test_project_clone_evict.sh` → 22 passed, 0 failed.
`bash bin/agents/tests/test_project_target.sh` → 22 passed, 0 failed.

## CHANGE LOG

- **2026-12-14** — opened for the rework of pull request 1209 (rework-1209-959ddf0).
