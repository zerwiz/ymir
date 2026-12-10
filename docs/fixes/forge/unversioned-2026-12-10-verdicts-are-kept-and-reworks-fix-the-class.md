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

### Proof

- `bin/forge/tests/test_judge_merge.sh`: 88 passed. New: a verdict is logged once with its items split; a second act on
  the same head logs nothing; `lessons` counts the rule an item cites.
- `bin/forge/tests/test_rework_spawn.sh`: 46 passed. New: the brief asks for the class, and names the wards as a command.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "Fix all problems".
