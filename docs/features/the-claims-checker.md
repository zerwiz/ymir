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
