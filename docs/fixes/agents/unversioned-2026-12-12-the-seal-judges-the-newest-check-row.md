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

- `bin/forge/check-rollup.py` — one rule, one place: keep the newest row per check, where
  - a check's identity is **(workflowName, name)** — or a StatusContext's `context` — because two
    workflows may carry a same-named job and one must not hide the other;
  - "newest" is the latest **`startedAt`**, never `completedAt`: a row that is still running carries
    `completedAt: 0001-01-01T00:00:00Z`, so that key would hide a pending run under an older green
    and the door would merge past a run it has not seen finish;
  - a newer **red** is never hidden by an older green: the newest row is the verdict, whatever it says;
  - a row's `id` is not in gh's rollup and is not used as a key.
- `bin/agents/pr-seal.sh` reads the rollup through it on **both** roads — the watch judgement and the
  judge's `seal <n> --repo --head`. The door's comment already promised the two roads could not
  disagree; until now each carried its own copy of the reader.
- `bin/gates/checks.d/9220-check-rollup.sh` keeps it so. No other reader is touched: `ship.sh` and
  `ship-watch.sh` report a rollup, they do not seal one.

### Test

`bash bin/forge/tests/test_check_rollup.sh` — six checks: the selftest's six planted rows, the CLI
keeping the newest row per check while other checks survive, a newer red refusing to be hidden, a
newer **running** row refusing to hide under an older green (the `0001-01-01` stamp, planted as
GitHub writes it), the same job name in two workflows kept as two rows, and `pr-seal.sh` carrying the
rule on both of its roads.

The rule was also replayed against the real record of #1101 (a 10:20Z success over a 09:40Z failure,
same sha): the patched reader prints `green:whole-tree, gitleaks, secret-guard`, where the door
before this change printed `red:whole-tree=failure`.

### The judge's three items on the first head, and what mended them

1. `completedAt` as the primary key hid a newer running row — mended: `startedAt` is the key, and the
   `0001-01-01` stamp is planted in the selftest and in the shell test.
2. A name-only identity let one workflow's red be hidden by another's green, and the `id` tiebreak was
   dead because gh's rollup carries no `id` — mended: identity is (workflowName, name) or `context`,
   the `id` key and every claim about it are gone from this note, the docstring, the selftest and the
   tests.
3. `bin/forge/INDEX.md` and `bin/agents/INDEX.md` were regenerated before #1112 landed, so they would
   have dropped its rows — mended: both were re-derived from the tree after merging #1112, and
   `bin/agents/INDEX.md` is `origin/main`'s own, this branch changes nothing in `bin/agents`.

### Limits

- The reader trusts GitHub's ordering data (`startedAt`, `completedAt`). A rerun of one suite replaces
  its own row, so only a second suite on one sha can produce two rows — which is the case this fixes.
- A stale row still shows on the pull request's own Checks tab until GitHub reaps it; this fix changes
  what the door judges, not what GitHub displays.

### Files

- `bin/forge/check-rollup.py`
- `bin/forge/tests/test_check_rollup.sh`
- `bin/gates/checks.d/9220-check-rollup.sh`
- `bin/agents/pr-seal.sh`
- `bin/forge/INDEX.md`
