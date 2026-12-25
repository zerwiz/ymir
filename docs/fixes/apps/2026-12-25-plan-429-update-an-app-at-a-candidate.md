# An app installs a candidate with --ref

**Component:** apps · **Date:** 2026-12-25 · **Plan:** 429 · **Law:** RULES/59

**Symptom.** RULES/59 says every machine installs an app's candidate with `apps.sh update <app> --ref <candidate>`,
but the door had no `--ref`: `update` only followed the app's default branch, so an app's waiting branches could not
be proven on a machine before their PR.

**Fix.** `apps.sh update <app> --ref <branch|commit>` fetches that ref, builds, runs the app's `--check` and its
preflight, and flips only on green, exactly like a plain update (desk law included). The app then records
`candidate-ref` in its home and stays on the candidate: a plain update or the sweep answers `on candidate` and
changes nothing, so a test in progress is not undone. When the candidate's branch has left origin (merged) the
next update follows the default branch again and drops the marker; `rollback` drops it too. A ref must be a plain
branch or commit name (no leading dash, no `..`, no spaces); `--ref` goes with `update <app>` only (never `--all`).

**Tests.** `bin/apps/tests/test_apps.py`: the candidate installs and holds, a red candidate never flips or marks,
a hostile ref is refused, `--ref` with `--all` or `check` is refused, rollback leaves the candidate.
