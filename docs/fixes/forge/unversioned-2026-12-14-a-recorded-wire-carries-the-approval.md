## forge · unversioned · 2026-12-14 — a recorded wire carries a remote approval, and a hold is bounded

The parent note for this work is `unversioned-2026-12-14-several-judges-placed-by-the-governor.md`. This one records the
mend its judge asked for on pull request #1175 (plan 407).

### What was wrong

A judge on another seat approves while CI is still running. Its report comes home, and later the seat-reap sweep reaps
the judge's tree, because `worktree-reap.py` reaps a closed `done:` tree as soon as its commits are on the remote. The
heart's merge door then asked that seat for the tripwire over its road, the seat answered 2 (no tree to search), and the
door returned in silence: no settle, no wake, no bound. The head marker stayed, so no fresh judge could be seated for
the head either. An approval nobody could carry out and nobody was told about.

### What changed

- `bin/forge/judge_place.py` — `pull` searches the judge's tree at the moment its verdict comes home, while the tree
  still stands, and writes the answer on that head's judged record as `wire=<code> <words>`. A recorded answer is never
  overwritten by a later pass, so a tree reaped afterwards keeps the answer it gave. `wire` is now a thin printer over
  `wire_answer`, which both verbs share.
- `bin/forge/judge-merge.sh` — for a record with `seat=`, `tripwire` reads the recorded `wire=` line first and only asks
  the seat live when there is none. The new `wire_hold` bounds the hold: past `YMIR_JUDGE_MAX_AGE` seconds (default
  7200, the bound the placer already lets a judge go on) the helm is woken once for that head and the hold stands — the
  door still merges nothing on a tree nothing searched.
- The fix note's own words about the merge door were corrected: the door's half landed in `e4e5b8b0c`, its `wire` verb,
  `tripwire_far`, and the strict answer on the seat, with six cases in `test_judge_merge.sh` proving it.

### Test

`bin/forge/tests/test_judge_merge.sh` now proves a clean wire recorded at fetch carries the approval after the tree is
reaped (with a seat that cannot run the wire, so nothing is asked live), a tripped wire recorded the same way voids the
approval, a hold past the bound wakes the helm once and not on every pass, and a hold inside the bound says nothing.
`bin/forge/tests/test_judge_place.sh` proves the fetch records the seat's clean answer and never overwrites it. Both fail
on the code before this change.

## CHANGE LOG

- 2026-12-14 — created by the worker of errand `rework-1175-e4e5b8b`, at the judge's rework items on pull
  request #1175, plan 407.
