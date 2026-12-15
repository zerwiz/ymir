# A pane is told the pin

**Date:** 2026-12-15 · **Component:** seat · **Plan:** 435 (P-0171)

## What broke

`herdr-server` is long-lived and keeps the profile it was started from. On the heart it carried
`BROKK_HOME` and `BROKK_ROOT_OVERRIDE=~/ymir`, so every judge and rework pane resolved Ymir from a working tree
366 commits behind main. Restarting the server closes every pane; the server's environment is not what a pane
spawner can change.

## The fix

`bin/seat/herdr-run.sh` states the pin for each child it spawns: every tab, split and workspace carries
`--env BROKK_ROOT_OVERRIDE=<pin>` and `--env BROKK_HOME=<home>`. The herdr server's inherited environment can no
longer decide which tree a pane runs.

## Test

`bin/seat/tests/test_herdr_passes_the_pin.sh` (gate `herdr-passes-the-pin`): a fake herdr records its arguments and
the pane is told the pin and the home. 2 passed.

## CHANGE LOG

- 2026-12-15 — written with the fix.
