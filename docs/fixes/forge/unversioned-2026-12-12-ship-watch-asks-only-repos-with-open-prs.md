# ship-watch asks only the repositories that hold an open pull request

**Date:** 2026-12-12 · **Component:** forge · **Found by:** plan 409 §5 (the lean house): the heart's journal, 24 hours
of timer jobs

## What broke

`ship-watch` runs every five minutes on the heart. For each of the **106** reviewer-merges repositories in the
registry it ran `gh pr list` and two Python starts, though only about fifteen hold an open pull request. Measured on
the heart, 2026-12-11 to 12: **245 passes, 17,148 s of CPU, about 70 s a pass: a fifth of a core, all day.** The
registry (500 KB) was also parsed with the pure-Python YAML loader.

## The fix

- One `gh search prs --owner <owner> --state open` per owner names the repositories that hold an open pull request,
  and only those go through the loop, which is unchanged: the same `gh pr list`, the same verdict, the same three
  yeses before a merge.
- If a search fails, every repository is asked, as before. The search index can trail a new pull request by a moment;
  the next pass finds it.
- The registry is read with the C loader where it exists (0.68 s → 0.08 s on a dev seat).

## Test

`bin/forge/tests/test_ship_watch_lean.sh`, against a fenced home and a fake `gh` that writes down each call: with the
search answering, only the repository with an open pull request is asked; one search per owner; with the search
failing, every repository is asked; the C loader. The old code fails the first, the second and the last.
`test_warden_lib.sh` and `test_wardens_off_until_named.sh` still pass.

## After merge

The next pass after the heart's pin moves. Nothing to restart (a timer job).
