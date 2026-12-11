# A resumed refresh keeps the seat's own edit

**Date:** 2026-12-11 · **Component:** home (pull request 1042, the judge's item on head `bae315858`)

## What was wrong

A refresh that was cut short is finished by the next pass from its saved plan. The plan was applied blindly: the
heart's copy was checked out, or a log's tail rewritten, even when the seat had edited that file after the cut. The
edit was lost without a word. Reproduced: seat a ships `two`, seat b's refresh is cut, b writes `mine, unshipped`,
`b.sync()` → the file reads `two`.

## The fix

- The plan records, for each file it will update, remove or rewrite, the hash the file had when planned and its base.
- A resumed plan touches a file only while it still has that hash, or already holds the finished result. Any other
  file is held with its base, as the normal plan holds a file changed here and not yet on the heart.

## Proof

```
uv run pytest -q tests/core/test_homedoor.py    # 26 passed; the new case fails on the old code at all three cuts
uv run pytest -q tests/core                     # 107 passed
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1042. Source: the judge's rework comment on head
  `bae315858`; the rework errand `rework-1042-ba71226` had died with its pane.
