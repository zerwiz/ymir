# The canary finds herdr and names its catalogue entries

**Date:** 2026-12-11 · **Component:** canary · **Found by:** the features council, ruling of 2026-12-11

## What broke

On the heart every dummy dispatch failed: a systemd user unit's PATH holds no `~/.local/bin`, so `herdr` was not found.
Its rows also could not be joined to the feature catalogue.

## The fix

`bin/canary/canary.py` adds the user's own bin folders to PATH. Every row of the record, the alert and `probes` carries
`entry`, the catalogue ID it proves.

The `arm` probe's `session=none` had another cause: nobody held the session lock. See the fleet note of the same day.

## The test

`systems/canary/test/cycle_test.exs`: every row names an entry file that exists.

## CHANGE LOG

- 2026-12-11 — written with the fix.
