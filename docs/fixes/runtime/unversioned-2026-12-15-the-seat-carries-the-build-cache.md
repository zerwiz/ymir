## runtime · unversioned · 2026-12-15 — the seat carries the build cache in its own environment

### Why
Plan 436 asks for one shared build target per project set by the build door **and by the seat environment**, never
per errand. The door alone is not enough: a worker that runs `cargo` directly, or a test that a worker starts
outside `build-nice.sh`, still wrote a private target under `~/.cache` — the shape that filled two machines
(P-0173, and P-0045/P-0143).

### What changed
`bin/seat/agent-scope.sh`, on the `--ceiling` road it uses to seat a worker, reads `bin/engine/build-cache.sh
env-pairs` and passes `YMIR_BUILD_CACHE`, `CARGO_TARGET_DIR`, `SCCACHE_DIR` (and `RUSTC_WRAPPER=sccache` where
sccache exists) into the scope's `env`. Every process in the scope — the harness, its builds, its subprocesses —
now writes the same shared target. `bin/agents/build-nice.sh` carries the same values for a step started outside a
scope (see the engine note).

### Files
- `bin/seat/agent-scope.sh`
- `bin/engine/build-cache.sh` (the door it reads)

### Proving it
`YMIR_SCOPE_DRY=1 bash bin/seat/agent-scope.sh --ceiling --name t -- true` names `CARGO_TARGET_DIR` in the env it
prints, and `bash bin/engine/tests/test_build_budget.sh` proves the value is the shared per-project target.

## CHANGE LOG

- 2026-12-15 — Sindri (errand fix-plan-436), plan 436. Source: the plan's first fix ("set by the build door and by
  the seat environment, never per errand").
