## forge · unversioned · 2026-12-10 — every verdict is kept, and a rework fixes the class, not the line

Two faults made the same item come back.

- A rework fixed the one line an item named and left its siblings. #1028 removed one model literal and the next judge
  found two more. #1035 blocked one wrapper command per round.
- Each new judgement rewrote the review's report, so a PR's earlier rounds were lost. Nothing could show which rule
  kept coming back: only 22 of the day's items could be recovered.

### What changed

- `bin/forge/judge-merge.sh` appends every verdict, once per head, to `state/verdicts.jsonl`: the result, the items split
  one per entry, and the rules they cite. `judge-merge.sh lessons` counts the rules the judges keep citing, and the
  rounds per PR; a rule seen twice wants a ward.
- `bin/forge/rework-spawn.sh`: the brief says to fix the class, not the line (search the whole change for every instance
  of each item). It also says to run `bash bin/gates/guards.sh --base origin/main`, which carries `lessons-guard.sh`,
  before the push, and to fix every finding in a touched file.
- `.agents/assets/templates/review-brief.template.md`: the judge names the class and lists every instance, and runs
  `lessons-guard.sh --head origin/<branch>` first.
- The verdict log and the `lessons` action met #1037's retry and held-verdict work in `bin/forge/judge-merge.sh` (judge
  of #1039, 2026-12-11). `origin/main` was merged into the branch and both sides are kept: the per-attempt retry unit
  name, the waiting-guard, the printed refusal, the one-wake-per-head guard and the held verdict stand beside the
  verdict log and `lessons`. The header's `--help` range is main's range form (`2,/^# Exit:/p`), not a line count, so
  the usage line this change adds is printed (a fixed `2,47p` had fallen out of date).

### Proof

- `bin/forge/tests/test_judge_merge.sh`: 99 passed on the merged head — both sides' cases (the retry hops, the waiting
  guard, the held verdict) and this change's (the verdict logged once per head, `lessons` counting the rule an item
  cites).
- `bin/forge/tests/test_rework_spawn.sh`: 58 passed on the merged head.
- `bash bin/forge/judge-merge.sh --help` prints the `lessons` usage line and the `Exit:` line.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Fix all problems".
- 2026-12-11 — forseti (rework errand `rework-1039-3d23ef9`): `origin/main` merged into the branch and both sides of
  `judge-merge.sh` recorded, with the `--help` range in its range form. Source: the judge of #1039, item 1.
