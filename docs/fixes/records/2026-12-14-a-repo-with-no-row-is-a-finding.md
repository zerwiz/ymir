# 2026-12-14 — a project with no row, or a row the forge disagrees with, is a finding (plan 345.4)

The registry held how each project is handled, but nothing said when a new repository had no row or when a row's
`visibility` was wrong.

- `bin/records/project.sh --github` compares the rows with the repositories of the operator's own accounts. A
  repository made in the last 90 days with no row, and a visibility that disagrees, are findings. Older gaps are
  counted in one line. A forge that does not answer is `unmeasured` (exit 3), never green.
- Eir gains the surface `projects` (report only).

Test: `bin/records/tests/test_project_registry.sh`.

## CHANGE LOG

- 2026-12-14 — written with the change.
