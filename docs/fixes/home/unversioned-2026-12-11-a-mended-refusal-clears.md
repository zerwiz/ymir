# A mended refusal clears, and the canary goes green

**Date:** 2026-12-11 · **Component:** home (pull request 1042, the judge's item 2 on head `f1cba4d3b`)

## What was wrong

A write the heart refused was moved to `refused/` with its reason, and there it stayed for ever. The feature page's
mend — `home-door.sh take <file>`, make the change again, `ship` — worked, but the entry was never cleared, so
`home-door.sh check` went on answering rc=1 with *"wait for a hand"* and the canary kept a "Needs you" row over a
write that had already been made again. No verb cleared it; the only way out was to delete a file by hand.

## The fix

- `Seat.refused_paths(entry)` reads the paths a refusal was about (a write's `files`, an append's `path`).
- `Seat.clear_refused(rels)` moves those entries to `refused/handled/` — the same shelf `settle_refused` already used,
  so nothing is deleted (Rule 11) and the record of the refusal stays.
- It is called in two places, because either answers the refusal on its own: `take()` (the documented mend) and
  `flush()` — a write or an append for that path that the heart has just accepted.
- `say_refused`'s help line now says the refusal clears when that path ships.

## Proof

```
uv run pytest -q tests/core/test_homedoor.py -k mended_refusal     # 1 passed
uv run pytest -q tests/core/test_homedoor.py                       # 28 passed
```

`test_the_mended_refusal_clears_and_the_canary_goes_green` reproduces the judge's sequence exactly: a stale write is
refused, `home-door.sh check` answers 1, then take → edit → ship, and the same check answers 0. On the old code it
fails on both ends: one refusal still in `refused/` after the mend, and `check` still 1.

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1042, errand `rework-1042-f1cba4d`. Source: the
  judge's item 2 on head `f1cba4d3b`.
