## agents · unversioned · 2026-12-25 — a judge writes its verdict once, and is seated with the judge's own profile on the engine road

### Why
Plan 459 measured the agents' tool calls over 30 days. 116 judge Writes were refused because the report shelf `state/eindri-reports/<review-id>.md` already held the last head's verdict, and Claude Code refuses a Write to a file it has not Read. `eindri-review-spawn.sh` now sets an earlier report aside as `<id>.prior-<stamp>.md` before the judge sits. The old file is kept, and it is out of the `pr-*-review.md` globs that the verdict readers use. The brief also tells the judge to Read a report it finds before writing over it. `YMIR_REVIEW_KEEP_REPORT=1` keeps the old behaviour, and a dry run moves nothing.

The re-cut found a second fault on the same seats. 214 of 244 judge seats launched by the engine ran the **worker** profile. `einherjar-spawn.sh` never passed `--role` to the engine, and `harness.build_launch_command` chose the profile with no role. The worker profile denies `Bash(*judge-merge.sh*)`, so a judge was refused even a `grep` of the file it was judging: 175 of the 176 refusals naming that script in 30 days were in judge seats. The role now travels. `einherjar-spawn.sh` hands `--role` to the engine, `seat.py` passes `errand.role`, and `build_launch_command` picks the profile by it. No profile was widened: a judge simply gets the profile RULES/08 already gives it.

### Files
- `bin/agents/eindri-review-spawn.sh`
- `.agents/assets/templates/review-brief.template.md`
- `bin/agents/einherjar-spawn.sh`
- `src/ymir_runtime/harness.py`
- `src/ymir_runtime/seat.py`
- `bin/agents/tests/test_review_report_set_aside.sh`
- `bin/gates/checks.d/9388-judge-report-set-aside.sh`
- `src/ymir_runtime/tests/test_seat_widening_wards.py` (EngineRoadRoleTest)
