# Generated registers are built at release, never committed by a PR (P-0023, P-0170)

**Date:** 2026-12-15 · **Component:** gate · **Plan:** 443

## What broke

The generated registers — `FEATURES.md`, the `bin/` inventory tree (`bin/README.md`, `bin/INDEX.md`,
`bin/<folder>/INDEX.md`), `.agents/backend/README.md` and the capability register with its fragments — were
still tracked in git even though `.gitignore` and plan 243 said they are built, not versioned. Every
merge rewrote them at the same sorted position, so open pull requests conflicted in files no hand wrote
(P-0170), and a gather batch stopped in the files hooks regenerate (P-0023, P-0040's same class).

## What changed

- The 27 generated register files left version control (`git rm --cached`; their working copies stay, and
  previously tracked paths are forbidden from coming back by the guard below).
- `.gitattributes` marks every generated register `linguist-generated=true`; `.gitignore` also ignores the
  obsolete `bin/.agents/` copy.
- `.githooks/generated-guard.sh` is the one rule: `--staged` unstages an added/modified generated file (the
  pre-commit hook calls it), and `--check` refuses a tracked or branch-added generated file. A one-time
  removal from tracking (status `D`) is allowed.
- `.githooks/pre-commit` runs the guard after the weave; the weave already skips staging ignored files.
- `bin/no-delete-guard.sh` treats a generated register leaving version control as a move to the build/generator,
  not a Rule 11 deletion of a source.
- `bin/engine/release.sh build` runs `bin/gates/registers.sh generate` and `bin/records/weave-features.sh`
  after checkout, so a release carries fresh registers; `bin/gates/ci-verify.sh` renders them once for gates
  that read them on a fresh checkout.
- `bin/gates/checks.d/0175-generated-unversioned.sh` runs the check on every PR/main, and
  `bin/gates/checks.d/0515-generated-unversioned-test.sh` runs the guard's test in a gate.

## Test

`bin/gates/tests/test_generated_unversioned.sh` — the staged guard unstages generated files and keeps ordinary
ones, untracking stays staged, no-delete-guard allows generated removal, `--check` refuses a re-added generated
file, the hook calls the guard, `.gitattributes` marks the set, and the release build generates them.

## Files

- `.githooks/generated-guard.sh`
- `.githooks/pre-commit`
- `.gitattributes`
- `.gitignore`
- `bin/no-delete-guard.sh`
- `bin/engine/release.sh`
- `bin/gates/ci-verify.sh`
- `bin/gates/checks.d/0175-generated-unversioned.sh`
- `bin/gates/checks.d/0515-generated-unversioned-test.sh`
- `bin/gates/tests/test_generated_unversioned.sh`
- `docs/features/one-door-for-the-registers.md`
- `docs/features/_catalogue/entries/00-014-record-generated-registers-are-built-at-release.md`
- `bin/forge/conflict-errand.md`, `bin/forge/repair-errand.md`

## CHANGE LOG

- **2026-12-15** — written with the change (plan 443): generated registers leave tracking, are marked
  linguist-generated, guarded at commit/PR, and built at release and CI. Source: plan 443.
