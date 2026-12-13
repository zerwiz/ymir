# The landing decision of a closed report is kept with the PR's state, so the sweep stops asking GitHub

**Date:** 2026-12-13 · **Component:** agents (`bin/agents/veil.py`, `bin/agents/veil.sh`,
`bin/agents/tests/test_veil_reaches_the_arm.sh`)

## What was wrong

The sweep settles a report about a **CLOSED**, unmerged pull request only when no landing duty stands behind
it. That is the point of the fix before this one — but the duty was decided on **every** sweep. A closed,
unlanded report stays `UNRECEIVED` by design, so on a cron beat of `@every:2` minutes every such report asked
GitHub again: `owed_row(it, check=True)` reaches `bin/forge/landing_owed.py` `owed_for`, which asks
`gh pr view <url>` for each URL a report names and `gh pr list --head <branch>` when its repo is on disk.
Nothing throttled it. Measured with a logging fake `gh`: five closed, unlanded reports cost 6, then 11, then
16 calls over three sweeps — the count grew by five every two minutes, and the `VEIL_SETTLE_EVERY_S` window
covered only the PR's state, not the decision drawn from it.

## What changed

- **The decision is cached with the state it was drawn from.** `settle-asked.json` now holds
  `{url: {"ts": …, "st": "CLOSED", "owed": {"agent <errand>": true}}}`. While the entry is inside
  `VEIL_SETTLE_EVERY_S` (600), `settled_by()` returns `None` for a report the cache already knows owes — it
  never calls `owed_row`, so neither `gh pr view` nor `gh pr list` runs. The same entry answers the next report
  about that PR from this sweep's `seen` map, and each report's duty is written into it once.
- **Nothing switches to `check=False`.** `landing_owed.owed_for(check=False)` returns `None` whenever the
  report names a URL, which would settle the very reports this keeps owed; the duty is still decided with
  `check=True`, only once per window.
- **An older cache is upgraded, never trusted blindly.** A bare number, or a `{"ts", "st"}` entry written by
  the previous code, still throttles the PR question, and the duty is decided on the next ask.
- **The claim is now what the code does.** `bin/agents/veil.sh`'s SETTLED paragraph and the note
  `docs/fixes/agents/2026-12-13-a-closed-pr-lands-nothing-so-it-cannot-settle-a-report.md` say one GitHub
  question per PR per window and one landing decision per report per window, instead of "one GitHub question"
  flatly.

## Proof

- `bash bin/agents/tests/test_veil_reaches_the_arm.sh`: 27 passed, 0 failed. The new checks: the first sweep
  does ask GitHub about the closed, unlanded report; a second sweep inside `VEIL_SETTLE_EVERY_S` adds no
  `pr view` and no `pr list` line to the fake `gh`'s log; the report is still `UNRECEIVED` afterwards. On the
  previous head `4a90010c3` the throttle check fails — the second sweep re-asks both `pr view` and `pr list`
  (26 passed, 1 failed).
- Measured with a logging fake `gh` and five closed, unlanded reports: 11 calls on the first sweep, then 0 and
  0 on the next two. Before the change: 6, 11, 16.
- `bash bin/agents/tests/test_veil.sh`: 26 passed, 0 failed.
