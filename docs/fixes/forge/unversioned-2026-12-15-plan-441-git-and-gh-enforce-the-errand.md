## forge · unversioned · 2026-12-15 — plan 441: the smith's git and gh enforce the errand's mode, owner and attribution

### Why

P-0175 and P-0181: two report-only workers pushed and opened PRs on an outside owner's repository, and Claude
workers outside Ymir still added a Co-Authored-By trailer and a Generated-with PR footer.

### Now

- New `bin/forge/smith-bin/git` shim: refuses a worker's `git push` when the errand's delivery mode is `report` or
  the remote owner is not in the operator's project registry, and refuses `checkout`/`switch`/`commit`/`reset` in
  the main checkout (P-0037).
- `bin/forge/smith-bin/gh` and `bin/forge/smith-gh` ask the same door before `gh pr create` and strip AI attribution
  trailers/footers from the title, body and body-file before the maker ward sees them.
- `bin/gates/guards/attribution-strip.py` is the one stripper shared with the commit-msg hooks.

### Verified

`bash bin/agents/tests/test_delivery_mode.sh` (git shim, gh shim, owner registry, attribution strip) ·
`bash bin/forge/tests/test_smith_gh.sh` · `bash tests/test_claude_seat_roles.sh`.

### Files

- `bin/forge/smith-bin/git`, `bin/forge/smith-bin/gh`, `bin/forge/smith-gh`
- `bin/gates/guards/attribution-strip.py`
- `.githooks/pre-push`, `.githooks/commit-msg`
- `bin/gates/worker-hooks/pre-commit`, `bin/gates/worker-hooks/commit-msg`, `bin/gates/worker-hooks/pre-push`
