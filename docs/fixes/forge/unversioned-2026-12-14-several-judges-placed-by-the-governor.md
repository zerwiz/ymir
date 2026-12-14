## forge · unversioned · 2026-12-14 — several judges at once, placed by the governor

Pull requests queued behind one judge on a CPU-only heart. The keeper seated one judge at a time; a second head was
only typed into another machine's agent pane, and on the heart that hand-off was switched off.

### What changed

- `bin/forge/judge_place.py` (new): asks the governor which seats have room, and plans one judge at a time onto the
  seat with the most measured headroom left, until none has room for one more. There is no slot count. A judge just
  seated is reckoned at 2 cores and 2 GB until the seat's own load shows it. A held, unmeasured or chilled seat gets
  none. It also seats a judge on another seat over its road, fetches the finished report to the heart, and lets go of a
  judge that gave no verdict so the head is placed again.
- `bin/forge/review-watch.sh` (keeper): fetches the other seats' reports, sweeps, then seats a judge for every unjudged
  head the plan has room for. One pass at a time. `YMIR_REVIEW_PLACE=off` keeps the one-judge road with its hand-off,
  which is also the road when nothing can be measured.
- `bin/agents/eindri-review-spawn.sh --merger <host>`: the judge is told that the heart carries its verdict out.
- A judge on another seat leaves no judged record there, so the merge door on that seat has nothing to act on. The
  heart holds the record.

One judge per head is unchanged: the head marker on the heart and the judge claim in the shared ledger. No merge gate
changed; one new test gate, `judge-place`. The merge door changed in one place, the tripwire below.

**The remote answer is checked before it is recorded.** The judged record is `key=value` lines and the door reads the
last one, so a line break in a seat's answer could retarget an approval. The heart now refuses the answer unless the
head is a 40-character commit id equal to the one the keeper asked for, and every path is absolute, printable and free
of `=`. Nothing is written for a refused answer.

**The tripwire follows the judge.** The tree of a judge on another seat, and that seat's record of it, are not on the
heart, so the door found no tree there and passed. For a judged record with `seat=` the door now runs the search on that
seat (the `wire` verb) and takes only that seat's own answer. An unreachable seat, a seat on a release without the verb,
or a missing tree or record holds the approval, unsettled, and it is asked again each pass. The helm landed the door's
half in `e4e5b8b0c`, because a worker does not edit the door that judges its work.

**The wire is searched while the tree stands, and a hold is bounded.** A judge approves while CI is still running, and
the seat-reap sweep reaps its tree as soon as the work is on the remote (`worktree-reap.py` reaps a closed `done:` tree
whose commits are pushed), so the live question would answer 2 for ever: the approval was held with no settle, no wake
and no bound, and the head marker then kept a fresh judge away. `judge_place.py pull` now searches the judge's tree the
moment its verdict comes home — the tree still stands there — and writes the answer on that head's judged record as
`wire=<code> <words>`. The door reads that line first, so the approval carries after the tree is gone; a record without
the line is still asked live, and a recorded answer is never overwritten by a later pass. The hold itself is bounded
too: past `YMIR_JUDGE_MAX_AGE` seconds (default 7200, the bound the placer already lets a judge go on) the helm is
woken once for that head, and the hold stands — nothing merges on a tree nothing searched, but a verdict nobody can
carry out is a person's to settle.

**A refusal about one pull request no longer stops the others.** Any refusal used to drop that seat for the whole
repository, and the first PR is asked first on every pass, so one held claim starved all behind it. A spine skip now
passes that PR by and keeps the slot; the heart's `seat` exits 3 for it. A seat fault still drops the seat. A skipped
spine, which exits 0, is no longer reported as a seated judge, here or on the one-judge road.

Test: `bin/forge/tests/test_judge_place.sh` (gate `judge-place`; it fails on the code before this change).
`bin/forge/tests/test_judge_merge.sh` runs its keeper block with `YMIR_REVIEW_PLACE=off`, because it proves that road,
and proves the tripwire over a stubbed road: a clean far tree merges, a plant on the far seat voids the approval and
wakes the arm holder, and a gone tree, a seat with no record of the judge, an unreachable seat and a seat that cannot
run the wire each hold. Three more cases prove the wire recorded at fetch (clean, tripped) and the wake past the bound.
