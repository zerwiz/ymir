#!/usr/bin/env bash
# no-launch-loop — ymir-app never relaunches an app inside its own launch, and the app-side check holds (2026-12-03).
gate no-launch-loop "ymir-app and every app launcher end; no hand-back loop" \
     bash "$ROOT/tests/test_ymir_app_no_relaunch.sh"
gate no-launch-loop-check "the launch-loop check fails an unguarded hand-off back to ymir-app" \
     bash "$ROOT/bin/apps/tests/test_launch_loop_check.sh"
