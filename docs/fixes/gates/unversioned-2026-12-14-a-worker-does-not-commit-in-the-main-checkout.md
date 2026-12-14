## gates · unversioned · 2026-12-14 — a worker does not commit in the main checkout

Two workers ran `git checkout` and edited in the main checkout instead of their own worktrees; their worktrees read
clean while the main tree carried 30 files of their work, and nothing refused it.

### What changed

- `bin/gates/guards/worker-checkout-guard.sh` (new), asked first by `.githooks/pre-commit`: a session with a worker's
  seat state (`…/ymir/seats/<name>`) may not commit in the main checkout. Worktrees and the helm are unaffected. It
  works for every harness, on a clone whose hooks are seated (`core.hooksPath .githooks`).

Test: `bin/gates/tests/test_worker_main_checkout.sh`.
