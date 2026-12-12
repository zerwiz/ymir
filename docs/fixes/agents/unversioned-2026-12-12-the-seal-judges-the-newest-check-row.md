## agents · unversioned · 2026-12-12 — the seal judges the newest check row, which is the row GitHub shows

### Why

A pull request's checks answer to its head sha. When a pull request is refused only by the identity
ward and its body is mended, nothing about the sha changes: the workflow listens to `pull_request`
opened/synchronized/reopened, so the mend is followed by a close/reopen, and GitHub records a
**second** check suite against the same sha. The old red row stays in `statusCheckRollup` beside the
new green one.

`pr-seal.sh` walked every row. On 2026-12-12 that made a head with `whole-tree` `completed/success`
(10:20Z suite) and `completed/failure` (09:40Z suite) read as **red**, on #1101 and #1098 alike.
Both heads were in fact green. Nothing a mend could do would remove the old row, so the two pull
requests could not be sealed at any head: the failure outlived its cause.

### What changed

- `bin/forge/check-rollup.py` — one rule, one place: the newest row per check name, with the row id
  as the tiebreak (GitHub issues it in order, so two passes judge the same row). A newer **red** is
  never hidden by an older green: the newest row is the verdict whatever it says.
- `bin/agents/pr-seal.sh` reads the rollup through it on **both** roads — the watch judgement and the
  judge's `seal <n> --repo --head`. The door's comment already promised the two roads could not
  disagree; until now they each carried their own copy of the reader.
- No other reader is touched. `ship.sh` and `ship-watch.sh` report a rollup, they do not seal one.

### Test

`bash bin/forge/tests/test_check_rollup.sh` — four checks: the selftest's five planted rows, the CLI
keeping the newest row per name while other names survive, a newer red refusing to be hidden, and
`pr-seal.sh` carrying the rule on both of its roads.

The rule was also replayed against the real record of #1101 (a 10:20Z success over a 09:40Z failure,
same sha): the patched reader prints `green:whole-tree, gitleaks, secret-guard`, where the door
before this change printed `red:whole-tree=failure`.

### Limits

- The reader trusts GitHub's ordering data (`completedAt`, `startedAt`, `id`). A rerun of one suite
  replaces its own row, so only a second suite on the same sha can produce two rows — which is the
  case this fix is about.
- A stale row still shows on the pull request's own Checks tab until GitHub reaps it; this fix
  changes what the door judges, not what GitHub displays.

### Files

- `bin/forge/check-rollup.py`
- `bin/forge/tests/test_check_rollup.sh`
- `bin/gates/checks.d/9220-check-rollup.sh`
- `bin/agents/pr-seal.sh`
