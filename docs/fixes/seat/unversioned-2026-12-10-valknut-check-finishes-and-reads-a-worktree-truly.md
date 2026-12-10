## seat · unversioned · 2026-12-10 — valknut-load --check finishes, and a sparse worktree reads as one home

`bin/seat/valknut-load.sh --check` stopped half way with `YMIR_RUNTIME_ROOT: unbound variable`, on every checkout.
On a machine with a pinned runtime it also said every worktree carried a second extension tree: it looked at the
pin's tree and took it for the worktree's own copy.

### What changed

- `bin/seat/valknut-load.sh` asks `bin/seat/runtime-root.sh` which runtime serves.
- When the extension source is the pin, the worktree question reads the worktree's own `.pi/extensions`.

### Proof

`bash bin/seat/valknut-load.sh --check` runs to its verdict; in a sparse worktree it prints `ONE HOME`.

## CHANGE LOG

- 2026-12-10 — written with plan 343.
