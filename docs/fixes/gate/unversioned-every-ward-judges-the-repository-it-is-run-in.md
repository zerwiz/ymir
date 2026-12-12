## gate · unversioned · 2026-12-11 — every ward judges the repository it is run in, not the one it lives in

### Why
Two checks lied, found 2026-12-11 (plan 357). `nda-guard.sh` took its repository from its own file's location, so run against another repository it judged Ymir's tree: it reported 39 lines from Ymir's `RULES/` while checking a different repository. About fifty of the wards in `bin/gates/guards/` did the same (`ROOT` from `BASH_SOURCE`), so any of them, run in another repository or through the gate pack, answered about Ymir. Measured on `main` by the new test: 135 wrong answers across the 55 wards that judge a repository. A third lie sat under them: `blocking-door-guard.sh check`, the call `guards.sh` makes, read the word `check` as a file name and judged nothing.

### Files
- `bin/gates/guards/target.py`
- `bin/gates/guards/*-guard.sh`, `bin/gates/guards/nda-guard.py`, `bin/gates/guards/public-guard.py`
- `bin/gates/guards/blocking-door-guard.sh`
- `bin/fleet/tests/test_hand_road.sh`
- `bin/gates/tests/test_guards_judge_their_repo.py`
- `bin/gates/checks.d/9310-guards-judge-their-repo.sh`
- `bin/gates/pack/files.txt`, `bin/collab/kit/scripts/gates/maker-guard.sh`
- `bin/agents/eir-doctor.sh`, `.agents/skills/lifecycle/smoke_test.sh`, `.agents/skills/galdr-ymirsystem/scripts/compliance-check.sh`
- `.agents/tests/branch-guard-delivery.test.sh`, `.agents/tests/branch-guard-documents.test.sh`, `.agents/tests/fixes-guard-deletion.test.sh`
- `bin/gates/checks/push-road.test.sh`, `bin/gates/tests/test_fixes_regate.sh`, `bin/gates/tests/test_nda_guard.sh`, `bin/gates/tests/test_people_guard_people.sh`, `bin/gates/tests/test_rules_compliance_env_file.sh`, `bin/gates/tests/test_rules_compliance_fork_sync.sh`, `bin/gates/tests/test_unit_settle.sh`
- `docs/fixes/gate/unversioned-every-ward-judges-the-repository-it-is-run-in.md`

### What
One resolver, `bin/gates/guards/target.py`, answers which repository a ward judges: `--repo DIR`, else `$YMIR_GUARD_ROOT`, else the repository the ward is run in, else (outside any repository, said aloud) the ward's own tree. Each shell ward evals it right after its own root is found, keeps its libraries on its own tree (`CODE`) and judges the answer (`ROOT`); the python wards import it. `CODE` is taken from the ward's own file first, before `$YMIR_GUARD_ROOT` can become `ROOT`, so a hoard-lib or a helper is never read out of the repository being judged. A ward that DELEGATES runs the helper from its own tree and hands it the repository judged: `$CODE/bin/... --root "$ROOT"` (docs-claims, features, fleet-version, home-contract, inventory, model-rows, registers, subsystem-docs, weave). The helpers carry the split through (`--root DIR`; `registers.sh` runs its own `inventory.sh`/`capabilities.sh` against it, and `inventory.sh` reads `help-line.py` from its own tree), so a repository that plants a `registers.sh` or `weave.sh` can no longer answer its own gate. `--install` verbs still mean the ward's own tree. The wards that judge something other than a repository (the home, installed launchers, an ssh config, a session) are listed in the test with what they do judge. `blocking-door-guard.sh` now accepts `check` and no argument, and judges the tracked scripts; that exposed one undeclared poll loop (a fake daemon in a test heredoc), now declared. `target.py` ships with the gate pack. Tests that copied a ward into a scratch repository now copy `target.py` too and run the ward from inside that repository; three callers that ran a ward from anywhere (`eir-doctor`, `smoke_test`, `compliance-check`) pass `--repo`.

### Verified
`python3 bin/gates/tests/test_guards_judge_their_repo.py`: for each of 55 wards a temp repository with a planted finding is refused and one without passes, run from inside it and again from elsewhere with `--repo`: 0 failures. The same test on `main`: 135 failures. For each delegating ward the test now runs a copy of the ward and ITS helper in a throwaway CODE tree against a judged repository carrying a planted helper; the judged helper records if it runs, and the test fails if it does. A new file in the guards folder that is in neither the test's table nor its list of non-repository wards fails the test. The existing ward tests that passed on `main` pass.

## CHANGE LOG

- **2026-12-11** — opened (errand checks-that-lie, plan 357).
- **2026-12-11** — rework (errand checks-that-lie, judge of #1052). The wards that delegate now run the helper from `$CODE` and pass `--root "$ROOT"`, and the eight helpers take `--root`; `CODE` is taken from the ward's own tree before `$YMIR_GUARD_ROOT` can set `ROOT` (9 wards). Why: the judge measured a planted `registers.sh`/`weave.sh` running and passing, and `CODE` read from the judged repo. Source: PR #1052 review, item 1 and item 2.
