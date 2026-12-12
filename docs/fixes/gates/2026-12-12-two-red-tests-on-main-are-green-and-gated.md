## gates · 2026-12-12 — the two tests red on main are green, and now gated

### Why

Plan 410's report named two tests that already failed on `main`: `defaults-guard-seat-paths` and
`gleipnir-machine-lock`. Neither ran in `ci-verify.sh`, so `main` drifted with nothing red.

**`defaults-guard-seat-paths.test.sh`** failed `the mended tree FAILS the ward`. Run over the whole tree,
`bin/gates/guards/defaults-guard.sh` found 29 rows. The pre-push run judges only the files a push adds, so each one
arrived unseen:

- 14 places guessed the home (`${YMIR_HOME:-$HOME/Documents/ymirhome}` or `~/Documents/ymirhome`) instead of asking the
  one resolver.
- 15 files used `$YMIR_HOME` and never resolved it. Five of those were the same scripts as above. Ten name it only in
  help text, messages or fixtures.

**`gleipnir-machine-lock.test.sh`** failed `pointer missing or wrong`. A guard added on 2026-11-25
(`_private_lock_over_home_state`) keeps a moved machine dir from writing the home's lock pointer. It counted only
`BROKK_STATE_OVERRIDE` as a moved state dir, but `hoard_state_dir` reads `YMIR_STATE_DIR` first. Every sandbox that pins
`YMIR_STATE_DIR` had its pointer refused.

### What changed

- The shell scripts (`yt-transcript.sh`, `huginn-web.sh`, `machine-record.sh`, `fleet-ensure.sh`, `merge-guard.sh`,
  `projects.sh`, `forge-dark.sh`) resolve the home with `ymir_home_root`, or its state with `hoard_state_dir`.
- The Python scripts (`work.py`, `gjallarhorn-publish.py`, `merge-tier.py`, `capability_cards.py`, `nornir-status.py`)
  call `ymir_runtime.paths.ymir_home`.
- The one-liner `figures.py` runs on another seat inline, with the same three steps: env, then the recorded choice, then
  the default built from path parts.
- The ten prose-only files carry the ward's own marker, `# defaults-guard: prose-only`.
- `src/ymir_runtime/state/lock.py`: `YMIR_STATE_DIR` counts as a moved state dir, like `BROKK_STATE_OVERRIDE`.
- New gates `defaults-guard-seat-paths` and `gleipnir-machine-lock` run both tests, so neither drifts again unseen.

### Proof

- `defaults-guard.sh --repo <tree> check`: `none` in both tables. Both tests exit 0.
- `test_clock_lock.sh` still passes, including `a private machine dir leaves the home's pointer alone`.
- The tests that reach every touched file pass. Three fail identically on `main`: `fm-bearings-snapshot`, `test_collab`
  and `test_roots_load_the_runtime`.
