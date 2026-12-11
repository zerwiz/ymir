# The push-road test proves the gate, not the machine's speed

**Date:** 2026-12-11 · **Component:** gates · **Found by:** the features council, ruling of 2026-12-11

## What broke

`bin/gates/checks/push-road.test.sh` was red. The budget check passed only when a real ward happened to overrun two
seconds. The stamp check could not switch to its probe branch over its own overlaid gate files, so it pushed the
wrong branch.

## The fix

The budget check plants a ward that sleeps two minutes and expects it to be cut off. The stamp check cuts its branch
from the tree under test, and its probe document carries a CHANGE LOG. The clone is its own `origin`, so the hook's fetch
cannot move the base back to the source checkout's local `main` and judge the whole branch under test.

## The test

The test itself: 10 pass, 0 fail, twice in a row.

## CHANGE LOG

- 2026-12-11 — written with the fix.
