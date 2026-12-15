## gates · unversioned · 2026-12-15 — the launcher test tells its seat the checkout's hooks are seated

`bin/gates/tests/test_opencode_launcher.sh` door 4 runs `eindri-start.sh` from the CI checkout, whose `.githooks` are present but not seated in git config. Plan 441's hooks check refused to seat before the tmux fallback opened a window, so the case failed on a clean runner.

### What changed

- Door 4 supplies `core.hooksPath=.githooks` in the child's `GIT_CONFIG_*` environment, so the real `.githooks` are consulted without mutating the runner's repo config.

Test: the test passes with an unseated `core.hooksPath=/dev/null` override and with the seated checkout.
