# The desk switch reader answers --help and guesses no home

**Date:** 2026-12-14 · **Component:** ward · **Found by:** the whole-tree check on zerwiz/ymir#1218

## What broke

`bin/ward/desk_switch.py`, new in that pull request, had no `--help`, and its command line fell back to a written home
folder when `YMIR_HOME` was not set.

## The fix

It answers `--help`, and takes the home only from `YMIR_HOME`, as the caller resolved it.
