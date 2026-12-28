## engine · 2026-12-28 — rework PR #1324: the app marker's repo and a failed checks row

**What was wrong.** `bin/engine/runtime-candidate.sh`'s `app_field` returned the registry's top-level
`repo: apps/<dir>` folder line for `repo` instead of the `git:` dict's `owner/repo`, so app markers stored the wrong
repo and `landed --repo owner/repo` never cleared them; `clear_mark` read `app` after deleting the marker, taking an
app candidate down the Ymir env-line path. A failed checks row from `bin/engine/candidate-follow.sh` could have only
green or `n/a` cells because the apps.sh check result was never encoded in a cell and `tests` stayed `n/a`, and
`bin/forge/candidate-table.py` ignored `state: FAIL`, so it reported that row Proven.

**The repair.** `app_field` now resolves `repo` from the `git:` dict only; `clear_mark` reads `app` before removing
the marker. `candidate-follow.sh` records the apps check in a new `apps_check` cell (and a non-zero check run with no
named red cell becomes `FAIL: checks exited N`), and a failed seam marks every check cell `FAIL`. `candidate-table.py`
refuses any state other than `ok`/`pass`/`green` (including `FAIL`) and prints the reason. The app test registry
mirrors `config/app-repos.yaml`'s real shape and asserts `repo=owner/repo` and that `landed` clears the app marker;
the candidate-table test covers a `FAIL` row whose cells are all green or `n/a`.

**Test.** `bin/engine/tests/test_candidate_follow.sh` (53 passed), `bin/engine/tests/test_runtime_candidate.sh`
(26 passed), `.agents/tests/gather.test.sh` (all passed), `python3 bin/forge/tests/test_candidate_table.py` (9
passed), `bash bin/gates/guards.sh --base origin/main` (no finding in a changed file).
