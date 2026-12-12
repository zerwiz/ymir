# review-watch rests between passes, and a pass costs seconds, not minutes

**Date:** 2026-12-11 · **Component:** forge · **Found by:** the watchtower, plan 409's first finding

## What broke

The watchtower read `review-watch` on the heart as *restarting*. It never rested. Its timer counted from the **start**
of a pass (`OnUnitActiveSec=3min`), and a pass took longer than three minutes. So each pass was followed at once by the
next, about one core around the clock.

The heart's journal for one pass (2026-12-11, 23:29:23 to 23:37:26) shows where the time went:

- **5 min 30 s in `judge-merge.sh sweep`.** Fifteen approvals held at T2 for the Allfather's seal stay unsettled. So
  every sweep read each one again: the verdict, a note to the well, `warden-policy.py keeps`, `gh repo view`, the PR's
  files twice (the void check and the tier), and the merge rule. That cost 5 to 40 s for each held PR, every three
  minutes, for PRs whose answer could not change. One of them, #991, was already merged.
- **About 50 s before the first line.** The keeper listed the kept repositories, then asked `warden-policy.py keeps`
  again for each of the 21 it had just been given.
- **About 1 s per PR with no local clone.** The registry was read again for each PR of the same repository.

Under all three sat one cost. The project registry (`hodd/identity/projects.yaml`) is about 500 KB. Each read used
PyYAML's pure-Python `safe_load`, about 5 s on this box. libyaml's `CSafeLoader` is the same safe loader in C, and reads
the file in 0.3 s. It is installed on every seat.

## The fix

- **The timer counts from the end.** `bin/engine/units.py` renders `OnUnitInactiveSec` for a timer marked `from: end`
  in `config/units.yaml`. `review-watch` is marked that way, so the next pass starts 3 minutes after the last one
  *ended*. A timer without the mark still counts from the start.
- **The registry is parsed in C, once per process.** `warden-policy.py` parses each file once with `CSafeLoader` (when
  present) and reuses it. The registry readers on the review road use the same loader: `clone_of` and `project_id_of`
  in `judge-merge.sh`, `clone_of` in `review-watch.sh`, and `lifecycle` in `bin/records/permissions.py`.
- **A held approval rests.** When the tier holds an approval, `judge-merge.sh` writes `<review>.<head>.held`. Later
  sweeps say *held for the Allfather's seal* and do nothing else until `YMIR_JUDGE_HOLD_RECHECK` seconds have passed
  (default 3600, so a tier switch he turns on is seen within the hour). A new judge or a new report ends the rest at
  once. When a held PR is rechecked and is found merged or closed, it is settled. A hold whose only reason is *could not
  read the PR's files* is a GitHub hiccup, so it is not remembered.
- **A tier that cannot answer holds.** Writing the test showed that when `merge-tier.py` crashes (for example on a
  file row with no `additions`), `tier_holds` read the failure as *not held*, and the approval went on to merge. A
  failed tier door now holds the approval as T2, and it is asked again on the next pass.
- **The well hears a verdict once per head.** Before, it was told again on every pass.
- **The keeper does not ask again what it was just told.** It no longer re-checks each kept repository. A `--repo` or
  `YMIR_REVIEW_REPOS` list is still filtered by name. Each repository's clone is looked up once per pass.

## The test

- `bin/engine/tests/test_units.sh`: the rendered `review-watch.timer` carries `OnUnitInactiveSec=3min` and no
  `OnUnitActiveSec`. `queue-warden.timer`, which has no mark, keeps `OnUnitActiveSec=10min`. 58 passed.
- `bin/forge/tests/test_judge_merge.sh` §6e: a T2 approval is held and remembered. The next act rests without asking
  the tier. A newer report is read at once. On its recheck, a held PR that was merged is settled. §6f: a tier door that
  crashes holds the approval. 100 passed, 0 failed (main: 95).
- Measured on heimdall: `warden-policy.py kept` took 1.52 s of CPU before and 0.27 s after.

## What must be done on the heart

The helm re-renders and reloads the timer on the heart, on the Allfather's word:
`bin/engine/units.sh write review-watch --no-restart && systemctl --user daemon-reload`.
This worker restarted nothing there.

## CHANGE LOG

- 2026-12-11 — written with the fix (plan 409, step 1's first finding).
