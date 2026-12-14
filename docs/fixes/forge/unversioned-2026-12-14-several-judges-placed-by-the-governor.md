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
  heart holds the record. The merge door itself is unchanged.

One judge per head is unchanged: the head marker on the heart and the judge claim in the shared ledger. No merge gate or merge door changed; one new test
gate, `judge-place`.

**The remote answer is checked before it is recorded.** The judged record is `key=value` lines and the door reads the
last one, so a line break in a seat's answer could retarget an approval. The heart now refuses the answer unless the
head is a 40-character commit id equal to the one the keeper asked for, and every path is absolute, printable and free
of `=`. Nothing is written for a refused answer.

**Still open: the tripwire on another seat.** The merge door searches the judge's tree only on its own machine, so a
remote verdict meets no tripwire yet. This change brings the placer's `wire` verb, which asks the judge's seat. The
door's side of it lands in its own pull request, judged by itself, because a worker does not edit the door that judges
its work. Until then `wire` answers "could not search" and nothing calls it.

**A refusal about one pull request no longer stops the others.** Any refusal used to drop that seat for the whole
repository, and the first PR is asked first on every pass, so one held claim starved all behind it. A spine skip now
passes that PR by and keeps the slot; the heart's `seat` exits 3 for it. A seat fault still drops the seat. A skipped
spine, which exits 0, is no longer reported as a seated judge, here or on the one-judge road.

Test: `bin/forge/tests/test_judge_place.sh` (gate `judge-place`; it fails on the code before this change).
`bin/forge/tests/test_judge_merge.sh` runs its keeper block with `YMIR_REVIEW_PLACE=off`, because it proves that road.
