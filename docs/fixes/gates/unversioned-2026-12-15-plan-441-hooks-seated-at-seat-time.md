## gates · unversioned · 2026-12-15 — plan 441: hooks are seated at seat time and attribution is stripped everywhere

### Why

P-0144, P-0037 and P-0181: the source clone had no git hooks seated, a plain project checkout met no gate at all,
and only Ymir's own commit-msg hook knew about AI attribution.

### Now

- New `bin/gates/hooks-seated.sh --check|--seat`: a checkout that ships `.githooks/` must have them seated; a plain
  project repository gets Ymir's `bin/gates/worker-hooks/` in its per-worktree git config (chaining any repository
  hook it already had).
- Every seat road (`eindri-start.sh`, `herdr-run.sh`, `einherjar-spawn.sh`, the engine) checks or seats the worktree
  and main checkout before launching; a missing gate on a Ymir-like checkout refuses the seat.
- `.githooks/commit-msg` strips AI attribution before maker-guard; `.githooks/pre-push` asks the delivery guard first.
- Three new gates in `bin/gates/checks.d/`: `9354-delivery-mode`, `9355-hooks-seated`, `9356-claude-attribution`.

### Verified

`bash bin/gates/tests/test_hooks_seated.sh` (gate `9355-hooks-seated`) ·
`bash bin/agents/tests/test_delivery_mode.sh` · `bash bin/gates/tests/test_worker_main_checkout.sh`.

### Files

- `bin/gates/hooks-seated.sh`
- `bin/gates/worker-hooks/{pre-commit,commit-msg,pre-push}`
- `bin/gates/guards/attribution-strip.py`
- `bin/gates/checks.d/9354-delivery-mode.sh`, `9355-hooks-seated.sh`, `9356-claude-attribution.sh`
- `.githooks/pre-push`, `.githooks/commit-msg`
