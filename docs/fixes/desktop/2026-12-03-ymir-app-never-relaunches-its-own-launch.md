# ymir-app never runs an app's start from inside that app's own launch

## What went wrong

`ymir-app` launched an installed app with `exec <home>/current/start.sh`, and Óðrerir's `start.sh` ended with
`exec ymir-app odrerir` once its hall answered. Each exec'd the other forever in the same pid: about 160 bash
and curl a second per click, two such loops on one box, load 16 to 20.

## What changed

The launch `ymir-app` makes carries `YMIR_APP_LAUNCHING=<app>`. Called back from inside that launch, it never
runs the app's start again: an Electron-view app gets its window (`scripts/electron.sh start --view`), any other
app gets exit 4 and one plain line. Óðrerir's own `start.sh` is mended in its repo too (`tests/test-start-ends.sh`).

## Proof

`tests/test_ymir_app_no_relaunch.sh` — a fake app whose hall already answers; the launch ends within a second and
its start runs once. On the old `ymir-app` the same test counts about 280 starts in its one second.

## CHANGE LOG

- 2026-12-03 — written with the fix.
