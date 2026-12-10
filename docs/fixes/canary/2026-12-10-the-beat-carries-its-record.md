## canary · 2026-12-10 — the beat carries its own fix note

### Why

The judge of PR #1032 refused its head `a214ec285`: `bin/gates/guards/fixes-guard.sh --check` printed
"refused — no fix note in this range". The range changes one file, `.canary/4efdac93/20261210155615.txt`, and
`branch-guard.sh --documents` does not count that path as a document, so the document road cannot carry it and no
rule on `origin/main` exempts `.canary/**` or a pull request into `canary/base`.

The canary exists to drive a dummy change through the **real** delivery chain — dispatch, work, report, review,
merge. An exemption would make the canary prove a road no real change takes, so the beat now travels with its
record instead: one fix note under its own component, `docs/fixes/canary/`, filed beside the one beat file. The
component needs no registration: `bin/gates/fixes.sh validate` treats every directory under `docs/fixes/` as a
component, and `fixes.sh record` keeps its own offer list unchanged.

The exemption road the judge also allowed — a `RULES/08` entry plus a `fixes-guard.sh` carve-out for `.canary/**`
against `canary/base` — is not taken here: it must land on `main` first, by its own pull request, with its own
fix note and test, and then the canary is re-run. That is a change of law, and it waits on the Allfather's word.

### Files

- `docs/fixes/canary/2026-12-10-the-beat-carries-its-record.md`
- `.canary/4efdac93/20261210155615.txt` (the beat this note records, and every later beat's note of the same shape)
