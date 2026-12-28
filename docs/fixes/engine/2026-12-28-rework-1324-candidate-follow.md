## engine · 2026-12-28 — rework PR #1324: the cutter's row, app candidates, fold fetch, retried pages

**What was wrong.** The candidate-follow delivery had five judge items: the cutter's own machine was marked
without `--from` and never sent its row; `fold` checked `origin/eindri/<id>` refs the pin had not fetched;
`apps.sh update` already had `--ref` but only Ymir candidates were wired, and the fix note said `--ref` was
missing; a failed silent-machine page was swallowed and the machine still marked silent; rows were `ok|FAIL`
TSV rather than `candidate-table.py`'s JSON row. A second rework found two more faults: `runtime-candidate.sh`'s
`app_field` returned the registry's top-level `repo: apps/<dir>` line instead of the `git:` dict's `owner/repo`, so
app markers stored the wrong repo and `landed --repo owner/repo` never cleared them, and `clear_mark` read `app`
after deleting the marker; a failed checks row from `candidate-follow.sh` could still have only green or `n/a`
cells because the apps.sh check result was never in a cell, while `candidate-table.py` ignored `state: FAIL` and
reported that row Proven.

**The repair.** `bin/engine/runtime-candidate.sh` writes `from` (default the marking machine) and `app`; an app
marker is ignored by the Ymir pin; `app_field` resolves `repo` from the `git:` dict only, and `clear_mark` reads
`app` before removing the marker. `bin/forge/gather.sh --candidate` passes `--from <cutter>`, detects an app
clone from the app registry and passes `--app <id>`, and the cutter's own tick records and sends its row.
`bin/engine/candidate-follow.sh` keeps each row as `candidate-table.py` JSON under
`state/runtime-candidate.rows/<branch>/<machine>.json`, runs `apps.sh update <app> --ref <branch>` for an app
candidate (or records `n/a`), writes the apps check to an `apps_check` cell (and turns any non-zero check run with
no named red cell into `FAIL: checks exited N`, with the seam marking every check cell `FAIL`), fetches the
candidate and finished refs into the pin before `fold` checks ancestry, returns the sender's status from `page`,
and leaves a machine unmarked (so the next `watch` retries) when a page fails. `bin/forge/candidate-table.py`
reads `apps_check` and refuses any state other than `ok`/`pass`/`green` (including `FAIL`), naming the reason.
The app test registry mirrors `config/app-repos.yaml`'s real shape and asserts `repo=owner/repo` and that
`landed` clears the app marker; the candidate-table test covers a `FAIL` row whose cells are all green or `n/a`.
Tests cover each item, including a real `gather.sh --candidate` run and an app candidate. Docs and the request
brief now state that `--ref` exists and app candidates are followed.

**Test.** `bin/engine/tests/test_candidate_follow.sh` (53 passed), `bin/engine/tests/test_runtime_candidate.sh`
(26 passed), `.agents/tests/gather.test.sh` (all passed, including `--from` and app candidate),
`bin/forge/tests/test_candidate_table.py` (9 passed), `bin/notify/tests/test_alarm_tiers.sh` (50 passed),
`bin/apps/tests/test_apps.py` (22 passed), and `bash bin/gates/guards.sh --base origin/main` (no finding in a
changed file).

## CHANGE LOG

- **2026-12-28** — gather-20261228-120815, rework item at judged head 09bafdae3. Folded the appended attempt-2
  section into the body, recorded the app-repo/`clear_mark` and `apps_check`/FAIL-state fixes, updated the test
  counts (53 candidate-follow, 9 candidate-table), and removed the duplicate note
  `docs/fixes/engine/2026-12-28-rework-1324-app-repo-and-fail-state.md`. Why: RULES/06 lessons-guard and the
  judge's rework item. Source: PR #1324 judge report at 09bafdae3; earlier history is git log.
- **2026-12-28** — gather-20261228-120815 (rework attempt 3): verified lessons-guard clean at ff229c5b1 (no
  appended dated section, no duplicate fix note), made the original fix note's body carry the current 53/9 counts,
  and refreshed the PR body proof and RULES/59 table to this head. No code changed. Source: judge report at
  09bafdae3.
