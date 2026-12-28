## engine · 2026-12-28 — rework PR #1324: the cutter's row, app candidates, fold fetch, retried pages

**What was wrong.** The candidate-follow delivery had five judge items: the cutter's own machine was marked
without `--from` and never sent its row; `fold` checked `origin/eindri/<id>` refs the pin had not fetched;
`apps.sh update` already had `--ref` but only Ymir candidates were wired, and the fix note said `--ref` was
missing; a failed silent-machine page was swallowed and the machine still marked silent; rows were `ok|FAIL`
TSV rather than `candidate-table.py`'s JSON row.

**The repair.** `bin/engine/runtime-candidate.sh` writes `from` (default the marking machine) and `app`; an app
marker is ignored by the Ymir pin. `bin/forge/gather.sh --candidate` passes `--from <cutter>`, detects an app
clone from the app registry and passes `--app <id>`, and the cutter's own tick records and sends its row.
`bin/engine/candidate-follow.sh` keeps each row as `candidate-table.py` JSON under
`state/runtime-candidate.rows/<branch>/<machine>.json`, runs `apps.sh update <app> --ref <branch>` for an app
candidate (or records `n/a`), fetches the candidate and finished refs into the pin before `fold` checks
ancestry, returns the sender's status from `page`, and leaves a machine unmarked (so the next `watch` retries)
when a page fails. Tests cover each item, including a real `gather.sh --candidate` run and an app candidate.
Docs and the request brief now state that `--ref` exists and app candidates are followed.

**Test.** `bin/engine/tests/test_candidate_follow.sh` (47 passed), `bin/engine/tests/test_runtime_candidate.sh`
(26 passed), `.agents/tests/gather.test.sh` (all passed, including `--from` and app candidate),
`bin/notify/tests/test_alarm_tiers.sh` (50 passed), `bin/apps/tests/test_apps.py` (22 passed), and
`bash bin/gates/guards.sh --base origin/main` (no finding in a changed file).

## 2026-12-28 — rework attempt 2: the app marker's repo and a failed checks row

**What was wrong.** `runtime-candidate.sh`'s `app_field` matched the registry's top-level `repo: apps/<dir>` line before
the `git:` line, so app markers stored `apps/<dir>` instead of `owner/repo` and `landed --repo owner/repo` never cleared
them; `clear_mark` read `app` after deleting the marker, so an app candidate took the Ymir env-line path. A failed
checks row from `candidate-follow.sh` could still be all green/`n/a` (the apps.sh check result was never put in a cell,
and `tests` was always `n/a`), while `candidate-table.py` ignored `state: FAIL` and reported it Proven.

**The repair.** `app_field` now resolves `repo` from the `git:` dict only and ignores the top-level folder `repo:`;
`clear_mark` reads `app` before removing the marker. `candidate-follow.sh` puts `apps.sh check` into a new `apps_check`
cell (and any non-zero check run with no named red cell records `FAIL: checks exited N`), and the failing seam marks
every check cell `FAIL`; `candidate-table.py` now refuses any state other than `ok`/`pass`/`green` (including `FAIL`),
with the reason in the problem line. The app test registry mirrors `config/app-repos.yaml`'s real shape and asserts
`repo=owner/repo`, and `landed` clears the app marker only for that repo; `test_candidate_table.py` covers a `FAIL` row
whose cells are all green/`n/a`.

**Test.** `bin/engine/tests/test_candidate_follow.sh` (53 passed), `bin/engine/tests/test_runtime_candidate.sh`
(26 passed), `.agents/tests/gather.test.sh` (all passed), `python3 bin/forge/tests/test_candidate_table.py` (9 passed),
`bash bin/gates/guards.sh --base origin/main` (no finding in a changed file).
