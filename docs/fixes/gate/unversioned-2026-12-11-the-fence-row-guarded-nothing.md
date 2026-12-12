# The fence row guarded nothing

**Date:** 2026-12-11 · **Component:** gate (pull request 1049, the judge's item on head `0521cf460`)

## What was wrong

The fence fix — a fenced `#` line is not a heading to the claims check — was proved by a row that put the fence
*before* the CHANGE LOG:

````
```
## not a heading
```

## CHANGE LOG

- **2026-11-14** — written with `bin/since-moved.sh`.
````

The old reader passed that too, so the row proved nothing about the fix. The case the fix actually closes is the
opposite one: a fenced `#` line *inside* a CHANGE LOG section, which the old reader took for a heading, closed the log
with it, and then read the entry below as a current claim.

## The fix

No code change. `bin/gates/tests/test_readme_claims.py` gains the row the judge named,
`test_a_fence_inside_the_change_log_does_not_close_it`, and keeps the earlier one:

````
## The door

## CHANGE LOG

```bash
# comment
```

- **2026-11-14** — written with `bin/since-moved.sh`.
````

It must exit 0, and it fails on `d58c749e6` (checked 1, missing 1, exit 1). Fences of tildes and of longer runs, and a
real heading after the log, were checked by hand against the same reader and behave the same way.

## Proof

```
python3 bin/gates/tests/test_readme_claims.py     # 11 passed
bash bin/gates/guards/registers-guard.sh          # every register current
bash bin/gates/guards.sh --base origin/main       # no finding on a file this push touched
```

The fence fix itself is recorded in `docs/fixes/gates/2026-12-11-a-fenced-hash-line-is-not-a-heading.md`.

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1049. Source: the judge's verdict on `0521cf460`,
  item 1; the rework errand `rework-1049-0521cf4`.
