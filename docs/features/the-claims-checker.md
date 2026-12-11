# The claims checker — does the document still name an open road?

**What it is.** `bin/gates/checks/readme-claims.sh` reads a user-facing document and checks its
factual claims against the tree: every repo path in backticks must exist, and `@zerwiz/*` packages
can be checked against the registry. It is run by the `docs-claims-guard`, and CI runs it over the
whole feature catalogue as a gate of its own (`bin/gates/checks.d/0580-readme-claims.sh`), so a
catalogue entry that names a missing path cannot merge.

**On the feature shelf it reads more closely.** In `docs/features/` it also checks a path followed by
arguments, a brace list (`dir/tool.{sh,py}`), a link target, and paths under `systems/`, `tests/`
and `ymir/`. A `config/` file resolves when the tree ships its `.example`. A file that lives in
another repository is written `owner/repo:path`.

**A CHANGE LOG entry is a record, not a claim.** An entry says what was true the day it was written — a
path before the file moved, a command before the door was renamed — and RULES/06 forbids rewriting it.
So the checker reads no path or package inside a `## CHANGE LOG` section (any heading level,
case-insensitive), and reads again from the next heading of the same or a higher level. The body above
the log is a claim and is held to the tree as it is now.

**What you need.** Nothing: it reads files.

**The commands**

```sh
bin/gates/checks/readme-claims.sh                 # README.md
bin/gates/checks/readme-claims.sh --npm           # …and verify @zerwiz/* against the registry
bin/gates/checks/readme-claims.sh --ports         # …and report what actually listens on a named port
bin/gates/checks/readme-claims.sh --catalogue     # every catalogue entry and feature page
bin/gates/checks/readme-claims.sh docs/lore.md FEATURES.md
bin/gates/guards/docs-claims-guard.sh check       # the ward, as guards.sh runs it
```

**How a line is waived.** Two ways, both written down:

- inline, on the line: `` `config/backend` <!-- stale-ok: the seat writes this at runtime --> ``
- in `docs/README-claims.waived`, one token per line, for something deliberately absent from a
  clone (the live cron file belongs to the hoard, so a clone ships only `.example`).

**What it found on its first run.** Five closed roads in the README — including a paragraph saying
the smithy's `@zerwiz/smiddja` name "was accepted twice and served never" while the registry
answered `0.1.1` — plus nine more across the feature pages, one of which described an opener that
had been deleted from the tree.

**Limits, said plainly.** It checks that a road is **open**, never whether the sentence is *true in
spirit*. A green ward is not a finished document (Rule 27).

**If it does not work.** Run it directly on one file; the row names the line and the token. A
`MISSING PATH` on something you believe exists is usually a moved file: fix the page, or waive it
with the reason.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-11** — council fix-first 10: the catalogue is checked in CI, and the feature shelf is read strictly.
- **2026-12-11** — the judge's item on pull request 1049: a CHANGE LOG entry is no longer read as a claim, so a document may keep the path a file had when the entry was written (RULES/06 forbids rewriting it). Two entries a fix-first had rewritten — the Health view's 2026-11-14 and Rödd's voice page 2026-11-08 — are restored verbatim; the checker stays green by the new rule rather than by a waiver. Proved by `python3 bin/gates/tests/test_readme_claims.py` (four rows: an entry is skipped, the body still fails, a section after the log is read again, a nested log ends with its parent).
