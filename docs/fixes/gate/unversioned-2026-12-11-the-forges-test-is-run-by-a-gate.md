## gate · unversioned · 2026-12-11 — the forge's severity test has a gate row of its own

### Files
- `bin/gates/checks.d/9310-pr-watch-severity.sh` — the gate CI runs, naming the test by path
- `tests/forge/test_pr_watch_severity.py` — the test it runs, which the reviewer's second item named
- `pyproject.toml` — `testpaths` now reads `tests/core` and `tests/forge`; the wider half of the same mend, from
  the heart's own loop on this branch

### Why

The reviewer's second item on pull request 1048 said it plainly: `tests/forge/test_pr_watch_severity.py` was run by
no gate. The reason is a path nobody had looked at. `bin/gates/checks.d/9270-pytest.sh` runs `pytest -q` in the locked
environment, and `pyproject.toml` sent a bare `pytest` to `testpaths = ["tests/core"]`. So the gate that was meant to
prove the tree's tests proved one directory of them, and every other test was reached only by a gate file that named
it by path. `tests/forge/` was new in this change and no gate file named it.

This is the same fault the note of 2026-12-06, *CI proves the author's door*, records, and the same remedy it took:
`9230-pr-seal-own.sh` names its test by path. The severity is the reason it matters — `bin/forge/pr-watch.sh` tells
the operator about a pull request at `MEDIUM`, because `HIGH` rings the phone and is kept for trouble, and a proof
nobody runs cannot keep a later hand from raising it back.

The class is answered from both ends, and the branch carries both: `testpaths` now includes `tests/forge`, so every
forge test runs in the pytest gate, and this row names this one, so a reader of a CI run sees the severity judged
rather than inferred.

### Verified

- `uv run --quiet --frozen --project . pytest -q tests/forge/test_pr_watch_severity.py` — 1 passed.
- `YMIR_GATE_CHECK_DIR=<the new file and 0000-lib.sh> bash bin/gates/ci-verify.sh` — the row
  `"pr-watch-severity","PASS"` appears and the run exits 0.
- `bash bin/gates/tests/test_gate_directory.sh` — 18 pass, 0 fail; the real gate list holds one file per gate.
- `bash bin/gates/guards.sh --base origin/main` — clean over the changed paths.

### What this note does not claim

Twelve python files at `tests/*.py`, and `bin/apps/tests/test_apps.py` and `bin/apps/tests/test_shared_copies.py`,
are named by no gate file either, for the same reason: a bare `pytest` never reaches them, and no gate names them by
path. Wiring them is its own errand, not a free one — six of the twelve fail today, one on a `pydantic` import the
locked environment does not carry. This note records that queue rather than letting the next reviewer find it again.

### CHANGE LOG

- **2026-12-11** — note written with the fix: item 2 of the reviewer's rework on pull request 1048, after the heart's
  own mend of the same branch widened `testpaths`.
