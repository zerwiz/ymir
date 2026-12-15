## agents · unversioned · 2026-12-15 — plan 441: a worker's delivery mode and seat are enforced, not trusted

### Why

Plan 441 closes the class of worker boundary faults (P-0008, P-0139, P-0175): a brief's mode was never read by
anything that acts, seat files could render from a worker worktree, and the role guesser could seat a work brief as
the read-only judge.

### Now

- A dispatcher writes `delivery=report|branch|push|merge` into the errand record (`eindri-start.sh`,
  `herdr-run.sh`, `einherjar-spawn.sh`, `eindri-dispatch.sh`, the engine); the coordinator reads it from the brief's
  own `# Task` words when no flag is given, never from the fixed core's quoted laws.
- `bin/agents/delivery-mode.sh` is the one reader: it refuses a push for `report`, a pull request for `report` or
  `branch`, and a worker's push/PR to a remote owner the operator's project registry does not claim.
- `seat-identity.sh` refuses to render seat files from a `.yggdrasil/` worktree when the pin has no role files or
  no `AGENTS.md` (P-0139), rather than falling back to the branch's text.
- The role guesser's test now lists 20 briefs (P-0008): finish / commit / open the PR force a writer role, while
  review / judge / audit briefs stay the judge's.

### Verified

`bash bin/agents/tests/test_delivery_mode.sh` (gate `9365-delivery-mode`) ·
`bash bin/agents/tests/test_seat_render_from_worktree.sh` (gate `9352-seat-render-worktree`) ·
`bash bin/agents/tests/test_eindri_role.sh` (gate `9331-eindri-role-guess`).

### Files

- `bin/agents/delivery-mode.sh`
- `bin/agents/eindri-start.sh`, `bin/seat/herdr-run.sh`, `bin/agents/einherjar-spawn.sh`,
  `bin/agents/eindri-dispatch.sh`, `bin/agents/eindri-acclaim.sh`, `bin/agents/pr-seal.sh`
- `bin/agents/seat-identity.sh`
- `bin/agents/tests/test_delivery_mode.sh`, `bin/agents/tests/test_eindri_role.sh`,
  `bin/agents/tests/test_seat_render_from_worktree.sh`, `bin/agents/tests/test_sender_direct.sh`
- `bin/gates/checks.d/9365-delivery-mode.sh`
