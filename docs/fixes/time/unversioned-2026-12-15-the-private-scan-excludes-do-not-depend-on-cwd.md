## time · unversioned · 2026-12-15 — the private-scan excludes do not depend on the caller's cwd

### Why

The sweep's ripgrep half passes `-g '!docs/fixes/**' -g '!bin/gates/guards/**'` and other excludes, so the
guards' own detection patterns and the historical notes that teach them are never judged. ripgrep matches
those globs against the caller's cwd, but Nornir runs a row with cwd = the home (`cron-run-job.sh`), while
the search path is the absolute checkout. Every `!` rule missed, so the guard scripts were reported as
`SECRET` findings on each sweep from 18:10 even on a clean tree — three findings that were really the wards
that spell the key-shape bait.

### The change

`bin/time/nornir-job-private-scan.sh`: the ripgrep half now runs `cd "$REPO"` before searching, so the
relative excludes are judged from the repository root whatever cwd the clock has.

### Proof

`bash bin/time/tests/test_private_scan_exit.sh` — the new §8 plants a guard file with an `AKIA…` example,
runs the sweep from outside the repo, and asserts it is excluded and the sweep is clean. Before this change
that property fails; after it passes.

### Files

- `bin/time/nornir-job-private-scan.sh`
- `bin/time/tests/test_private_scan_exit.sh`
- this note
